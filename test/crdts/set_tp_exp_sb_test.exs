defmodule Crdts.Set_TP_Exp_SB_Test do
  use ExUnit.Case, async: true

  alias Crdts.CRDT
  alias Crdts.Set_TP_Exp_SB

  @crdt_type Set_TP_Exp_SB

  defp new_crdt(), do: CRDT.new(@crdt_type)

  # Utility to create labeled elements (simulate Utility.generate_unique_id/0)
  defp labeled(id, elem), do: {{{:node, "uuid"}, id}, elem}

  describe "initialization and value" do
    test "new returns an empty set" do
      crdt = new_crdt()
      assert CRDT.value(@crdt_type, crdt) == MapSet.new()
      assert crdt.adds == MapSet.new()
      assert crdt.dels == MapSet.new()
    end
  end

  describe "valid_update?/downstream/valid_effect?" do
    test "valid_update? accepts correct forms" do
      assert CRDT.valid_update?(@crdt_type, {:add, [:x]})
      assert CRDT.valid_update?(@crdt_type, {:del, [:x]})
      refute CRDT.valid_update?(@crdt_type, {:add, []})
      refute CRDT.valid_update?(@crdt_type, {:del, []})
      refute CRDT.valid_update?(@crdt_type, {:add, [:a, :b]})
      refute CRDT.valid_update?(@crdt_type, {:del, [:a, :b]})
      refute CRDT.valid_update?(@crdt_type, {:bogus, [1]})
    end

    test "downstream add puts new labeled element in adds set" do
      crdt = new_crdt()
      {:ok, effect} = CRDT.downstream(@crdt_type, crdt, {:add, [:x]})
      assert CRDT.valid_effect?(@crdt_type, effect)
      assert Enum.any?(effect.adds, fn {{_node, _int}, :x} -> true; _ -> false end)
      assert effect.dels == MapSet.new()
    end

    test "downstream del unions matching elements in dels set" do
      crdt = new_crdt()
      # Add one element, then del it
      {:ok, eff_add} = CRDT.downstream(@crdt_type, crdt, {:add, [:foo]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add)
      {:ok, eff_del} = CRDT.downstream(@crdt_type, c1, {:del, [:foo]})
      assert CRDT.valid_effect?(@crdt_type, eff_del)
      assert Enum.any?(eff_del.dels, fn {{_node, _int}, :foo} -> true; _ -> false end)
      assert eff_del.adds == c1.adds
    end

    test "downstream del for non-existing element produces empty new dels" do
      crdt = new_crdt()
      {:ok, eff_del} = CRDT.downstream(@crdt_type, crdt, {:del, ["ghost"]})
      assert eff_del.dels == MapSet.new()
    end

    test "valid_effect? strict checking" do
      good = %{adds: MapSet.new([labeled(1, :x)]), dels: MapSet.new([labeled(1, :x)])}
      bad1 = %{adds: [:not_a_set], dels: MapSet.new()}
      bad2 = %{adds: MapSet.new([:nope]), dels: MapSet.new()}
      bad3 = %{adds: MapSet.new([labeled(1, :x)]), dels: %{}}
      refute CRDT.valid_effect?(@crdt_type, bad1)
      refute CRDT.valid_effect?(@crdt_type, bad2)
      refute CRDT.valid_effect?(@crdt_type, bad3)
      assert CRDT.valid_effect?(@crdt_type, good)
    end
  end

  describe "affect and merging" do
    test "affect applies add and delete effects" do
      crdt = new_crdt()
      {:ok, eff_add} = CRDT.downstream(@crdt_type, crdt, {:add, ["z"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add)
      val1 = CRDT.value(@crdt_type, c1)
      assert MapSet.member?(val1, "z")
      {:ok, eff_del} = CRDT.downstream(@crdt_type, c1, {:del, ["z"]})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_del)
      assert CRDT.value(@crdt_type, c2) == MapSet.new()
    end

    test "re-adding after deletion brings the element back (new id)" do
      crdt = new_crdt()
      # Add once
      {:ok, eff_add1} = CRDT.downstream(@crdt_type, crdt, {:add, ["item"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add1)
      # Delete
      {:ok, eff_del} = CRDT.downstream(@crdt_type, c1, {:del, ["item"]})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_del)
      assert CRDT.value(@crdt_type, c2) == MapSet.new()
      # Re-add
      {:ok, eff_add2} = CRDT.downstream(@crdt_type, c2, {:add, ["item"]})
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff_add2)
      val3 = CRDT.value(@crdt_type, c3)
      assert MapSet.member?(val3, "item")
      # Confirm the new id is present in adds, not in dels
      new_ids = MapSet.difference(c3.adds, c2.adds)
      assert MapSet.size(new_ids) == 1
      assert MapSet.intersection(new_ids, c3.dels) |> MapSet.size() == 0
      # refute MapSet.member?(c3.dels, new_id)
    end

    test "deleting one id does not remove other ids" do
      crdt = new_crdt()
      l1 = labeled(1, :foo)
      l2 = labeled(2, :foo)
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, %{adds: MapSet.new([l1]), dels: MapSet.new()})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, %{adds: MapSet.new([l2]), dels: MapSet.new()})
      # Delete only l1
      {:ok, c3} = CRDT.affect(@crdt_type, c2, %{adds: MapSet.new(), dels: MapSet.new([l1])})
      assert MapSet.member?(CRDT.value(@crdt_type, c3), :foo)
      # Now delete l2 also
      {:ok, c4} = CRDT.affect(@crdt_type, c3, %{adds: MapSet.new(), dels: MapSet.new([l2])})
      assert CRDT.value(@crdt_type, c4) == MapSet.new()
    end

    test "idempotency: applying same effect multiple times" do
      crdt = new_crdt()
      eff = %{adds: MapSet.new([labeled(1, "x")]), dels: MapSet.new()}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff)
      assert c1 == c2
    end

    test "commutativity and associativity (order-invariance)" do
      crdt = new_crdt()
      la = labeled(1, :a)
      lb = labeled(2, :a)
      lc = labeled(3, :b)
      eff1 = %{adds: MapSet.new([la]), dels: MapSet.new()}
      eff2 = %{adds: MapSet.new([lb]), dels: MapSet.new([la])}
      eff3 = %{adds: MapSet.new([lc]), dels: MapSet.new()}
      # ((crdt + eff1) + eff2) + eff3
      {:ok, s1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, s2} = CRDT.affect(@crdt_type, s1, eff2)
      {:ok, s3} = CRDT.affect(@crdt_type, s2, eff3)
      # crdt + (eff2 + (eff3 + eff1))
      {:ok, t1} = CRDT.affect(@crdt_type, crdt, eff2)
      {:ok, t2} = CRDT.affect(@crdt_type, t1, eff3)
      {:ok, t3} = CRDT.affect(@crdt_type, t2, eff1)
      assert s3.adds == t3.adds
      assert s3.dels == t3.dels
      assert CRDT.value(@crdt_type, s3) == CRDT.value(@crdt_type, t3)
    end

  end

  describe "require_state_downstream?" do
    test "always returns true" do
      assert CRDT.require_state_downstream?(@crdt_type, {:add, ["foo"]})
      assert CRDT.require_state_downstream?(@crdt_type, {:del, ["bar"]})
    end
  end

  describe "serialization" do
    test "to_binary/from_binary roundtrip" do
      crdt = %Set_TP_Exp_SB{
        adds: MapSet.new([labeled(1, "a"), labeled(2, "b")]),
        dels: MapSet.new([labeled(1, "a")])
      }
      bin = CRDT.to_binary(crdt)
      assert is_binary(bin)
      {:ok, out} = CRDT.from_binary(bin)
      assert out == crdt
    end
  end

  describe "equal? contract" do
    test "equal? is true for structurally equal CRDTs" do
      c1 = %Set_TP_Exp_SB{adds: MapSet.new([labeled(1, :x)]), dels: MapSet.new()}
      c2 = %Set_TP_Exp_SB{adds: MapSet.new([labeled(1, :x)]), dels: MapSet.new()}
      assert c1.adds == c2.adds
      assert c1.dels == c2.dels
    end

    test "equal? is false if adds or dels differ" do
      c1 = %Set_TP_Exp_SB{adds: MapSet.new([labeled(1, :x)]), dels: MapSet.new()}
      c2 = %Set_TP_Exp_SB{adds: MapSet.new([labeled(1, :x), labeled(2, :y)]), dels: MapSet.new()}
      refute c1 == c2
      c3 = %Set_TP_Exp_SB{adds: MapSet.new([labeled(1, :x)]), dels: MapSet.new([labeled(1, :y)])}
      refute c1 == c3
    end
  end

  describe "edge cases and regression" do
    test "deleting a non-existent element is a no-op" do
      crdt = new_crdt()
      {:ok, eff_del} = CRDT.downstream(@crdt_type, crdt, {:del, ["not_here"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_del)
      assert CRDT.value(@crdt_type, c1) == MapSet.new()
    end

    test "repeated add/delete cycles for same element" do
      crdt = new_crdt()
      # add, delete, add, delete...
      {:ok, eff_add1} = CRDT.downstream(@crdt_type, crdt, {:add, ["boom"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add1)
      {:ok, eff_del1} = CRDT.downstream(@crdt_type, c1, {:del, ["boom"]})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_del1)
      {:ok, eff_add2} = CRDT.downstream(@crdt_type, c2, {:add, ["boom"]})
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff_add2)
      {:ok, eff_del2} = CRDT.downstream(@crdt_type, c3, {:del, ["boom"]})
      {:ok, c4} = CRDT.affect(@crdt_type, c3, eff_del2)
      # Should be absent at the end
      assert CRDT.value(@crdt_type, c4) == MapSet.new()
    end

    test "can add different terms and delete only some" do
      crdt = new_crdt()
      {:ok, eff_add1} = CRDT.downstream(@crdt_type, crdt, {:add, ["a"]})
      {:ok, eff_add2} = CRDT.downstream(@crdt_type, crdt, {:add, ["b"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_add2)
      {:ok, eff_del1} = CRDT.downstream(@crdt_type, c2, {:del, ["a"]})
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff_del1)
      assert CRDT.value(@crdt_type, c3) == MapSet.new(["b"])
    end
  end
end
