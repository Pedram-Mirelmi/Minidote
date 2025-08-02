defmodule Crdts.SetDWSBTest do
  use ExUnit.Case, async: true

  alias Crdts.CRDT
  alias Crdts.Set_DW_SB

  @crdt_type Set_DW_SB

  defp new_crdt(), do: CRDT.new(@crdt_type)

  describe "initialization and value" do
    test "new returns an empty set" do
      crdt = new_crdt()
      assert CRDT.value(@crdt_type, crdt) == MapSet.new()
      assert crdt.adds == MapSet.new()
      assert crdt.dels == MapSet.new()
    end
  end

  describe "valid_update?/downstream/valid_effect?" do
    test "valid_update? recognizes valid adds/dels" do
      assert CRDT.valid_update?(@crdt_type, {:add, [:a]})
      assert CRDT.valid_update?(@crdt_type, {:del, ["abc"]})
    end

    test "valid_update? rejects bad ops and arities" do
      refute CRDT.valid_update?(@crdt_type, {:add, []})
      refute CRDT.valid_update?(@crdt_type, {:del, []})
      refute CRDT.valid_update?(@crdt_type, {:add, [:a, :b]})
      refute CRDT.valid_update?(@crdt_type, {:del, [1,2]})
      refute CRDT.valid_update?(@crdt_type, {:membership, [:a]})
      refute CRDT.valid_update?(@crdt_type, {:bogus, []})
    end

    test "downstream produces valid effect for add" do
      crdt = new_crdt()
      {:ok, effect} = CRDT.downstream(@crdt_type, crdt, {:add, [:a]})
      assert CRDT.valid_effect?(@crdt_type, effect)
      assert MapSet.member?(effect.adds, :a)
      assert effect.dels == MapSet.new()
    end

    test "downstream produces valid effect for del" do
      crdt = new_crdt()
      {:ok, effect} = CRDT.downstream(@crdt_type, crdt, {:del, [:b]})
      assert CRDT.valid_effect?(@crdt_type, effect)
      assert MapSet.member?(effect.dels, :b)
      assert effect.adds == MapSet.new()
    end

    test "downstream error on invalid update (bad arity/type)" do
      crdt = new_crdt()
      assert_raise FunctionClauseError, fn ->
        CRDT.downstream(@crdt_type, crdt, {:add, []})
      end
    end

    test "valid_effect? rejects effects with wrong types" do
      assert not CRDT.valid_effect?(@crdt_type, %{adds: [:not_set], dels: MapSet.new()})
      assert not CRDT.valid_effect?(@crdt_type, %{adds: MapSet.new(), dels: [:nope]})
      assert not CRDT.valid_effect?(@crdt_type, %{adds: %{}, dels: %{}})
      assert not CRDT.valid_effect?(@crdt_type, :random)
    end
  end

  describe "affect and merging" do
    test "affect applies an add effect" do
      crdt = new_crdt()
      {:ok, eff} = CRDT.downstream(@crdt_type, crdt, {:add, [:hello]})
      {:ok, c2} = CRDT.affect(@crdt_type, crdt, eff)
      assert CRDT.value(@crdt_type, c2) == MapSet.new([:hello])
    end

    test "affect applies a delete effect" do
      crdt = new_crdt()
      {:ok, eff_add} = CRDT.downstream(@crdt_type, crdt, {:add, [:foo]})
      {:ok, c2} = CRDT.affect(@crdt_type, crdt, eff_add)
      {:ok, eff_del} = CRDT.downstream(@crdt_type, c2, {:del, [:foo]})
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff_del)
      assert CRDT.value(@crdt_type, c3) == MapSet.new()
    end

    test "affect is idempotent (double application doesn't change state)" do
      crdt = new_crdt()
      {:ok, eff_add} = CRDT.downstream(@crdt_type, crdt, {:add, [:a]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_add)
      assert CRDT.value(@crdt_type, c1) == CRDT.value(@crdt_type, c2)
    end

    test "add, then delete, then re-add - last write wins is delete" do
      crdt = new_crdt()
      {:ok, eff_add} = CRDT.downstream(@crdt_type, crdt, {:add, [:x]})
      {:ok, eff_del} = CRDT.downstream(@crdt_type, crdt, {:del, [:x]})

      # Add, then delete: should be deleted
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_del)
      assert CRDT.value(@crdt_type, c2) == MapSet.new()

      # Now try to re-add: DW means delete always wins, so even if re-added, it's out!
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff_add)
      assert CRDT.value(@crdt_type, c3) == MapSet.new()
    end

    test "delete, then add - still out (delete wins)" do
      crdt = new_crdt()
      {:ok, eff_del} = CRDT.downstream(@crdt_type, crdt, {:del, ["y"]})
      {:ok, eff_add} = CRDT.downstream(@crdt_type, crdt, {:add, ["y"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_del)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_add)
      assert CRDT.value(@crdt_type, c2) == MapSet.new()
    end

    test "merging two replicas: union for adds/dels, value is difference" do
      # Replica 1: add :a, delete :b
      crdt1 = new_crdt()
      {:ok, eff_add_a} = CRDT.downstream(@crdt_type, crdt1, {:add, [:a]})
      {:ok, eff_del_b} = CRDT.downstream(@crdt_type, crdt1, {:del, [:b]})
      {:ok, r1} = CRDT.affect(@crdt_type, crdt1, eff_add_a)
      {:ok, r1} = CRDT.affect(@crdt_type, r1, eff_del_b)

      # Replica 2: add :b, delete :a
      crdt2 = new_crdt()
      {:ok, eff_add_b} = CRDT.downstream(@crdt_type, crdt2, {:add, [:b]})
      {:ok, eff_del_a} = CRDT.downstream(@crdt_type, crdt2, {:del, [:a]})
      {:ok, r2} = CRDT.affect(@crdt_type, crdt2, eff_add_b)
      {:ok, r2} = CRDT.affect(@crdt_type, r2, eff_del_a)

      # Merge: should be adds: [:a, :b], dels: [:a, :b], so value is empty set
      merged_adds = MapSet.union(r1.adds, r2.adds)
      merged_dels = MapSet.union(r1.dels, r2.dels)
      merged = %Set_DW_SB{adds: merged_adds, dels: merged_dels}
      assert CRDT.value(@crdt_type, merged) == MapSet.new()
    end

    test "commutativity: order of effects does not change final value" do
      crdt = new_crdt()
      {:ok, eff_add1} = CRDT.downstream(@crdt_type, crdt, {:add, [:z]})
      {:ok, eff_del1} = CRDT.downstream(@crdt_type, crdt, {:del, [:z]})

      # Apply add then del
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_del1)

      # Apply del then add
      {:ok, d1} = CRDT.affect(@crdt_type, crdt, eff_del1)
      {:ok, d2} = CRDT.affect(@crdt_type, d1, eff_add1)

      assert CRDT.value(@crdt_type, c2) == CRDT.value(@crdt_type, d2)
      assert CRDT.value(@crdt_type, c2) == MapSet.new()
    end

    test "associativity: grouping effects in any way is safe" do
      crdt = new_crdt()
      {:ok, eff_a} = CRDT.downstream(@crdt_type, crdt, {:add, ["a"]})
      {:ok, eff_b} = CRDT.downstream(@crdt_type, crdt, {:add, ["b"]})
      {:ok, eff_c} = CRDT.downstream(@crdt_type, crdt, {:del, ["a"]})

      # ((a + b) + c)
      {:ok, s1} = CRDT.affect(@crdt_type, crdt, eff_a)
      {:ok, s2} = CRDT.affect(@crdt_type, s1, eff_b)
      {:ok, s3} = CRDT.affect(@crdt_type, s2, eff_c)
      # (a + (b + c))
      {:ok, t1} = CRDT.affect(@crdt_type, crdt, eff_b)
      {:ok, t2} = CRDT.affect(@crdt_type, t1, eff_c)
      {:ok, t3} = CRDT.affect(@crdt_type, t2, eff_a)
      assert CRDT.value(@crdt_type, s3) == CRDT.value(@crdt_type, t3)
    end
  end

  describe "require_state_downstream?" do
    test "always returns true" do
      assert CRDT.require_state_downstream?(@crdt_type, {:add, [1]})
      assert CRDT.require_state_downstream?(@crdt_type, {:del, ["foo"]})
    end
  end

  describe "serialization" do
    test "can serialize and deserialize a CRDT" do
      crdt = %Set_DW_SB{adds: MapSet.new([1,2]), dels: MapSet.new([2])}
      bin = CRDT.to_binary(crdt)
      assert is_binary(bin)
      {:ok, des} = CRDT.from_binary(bin)
      assert des == crdt
    end

  end

  describe "equal? contract" do
    test "equal? true for same sets" do
      s1 = %Set_DW_SB{adds: MapSet.new([:x]), dels: MapSet.new([:y])}
      s2 = %Set_DW_SB{adds: MapSet.new([:x]), dels: MapSet.new([:y])}
      assert CRDT.equal?(@crdt_type, s1, s2)
    end

    test "equal? false for different adds or dels" do
      s1 = %Set_DW_SB{adds: MapSet.new([:a]), dels: MapSet.new()}
      s2 = %Set_DW_SB{adds: MapSet.new([:a, :b]), dels: MapSet.new()}
      refute CRDT.equal?(@crdt_type, s1, s2)
      s3 = %Set_DW_SB{adds: MapSet.new([:a]), dels: MapSet.new([:b])}
      refute CRDT.equal?(@crdt_type, s1, s3)
    end
  end

  describe "edge cases and fuzzing" do
    test "adding, deleting, and re-adding different elements" do
      crdt = new_crdt()
      {:ok, eff_add1} = CRDT.downstream(@crdt_type, crdt, {:add, [1]})
      {:ok, eff_add2} = CRDT.downstream(@crdt_type, crdt, {:add, [2]})
      {:ok, eff_del1} = CRDT.downstream(@crdt_type, crdt, {:del, [1]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_add2)
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff_del1)
      assert CRDT.value(@crdt_type, c3) == MapSet.new([2])
    end

    test "add/delete with different term types" do
      crdt = new_crdt()
      {:ok, eff_add} = CRDT.downstream(@crdt_type, crdt, {:add, ["string"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add)
      {:ok, eff_del} = CRDT.downstream(@crdt_type, c1, {:del, ["string"]})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_del)
      assert CRDT.value(@crdt_type, c2) == MapSet.new()
    end

    test "deleting a non-existent element is a no-op" do
      crdt = new_crdt()
      {:ok, eff_del} = CRDT.downstream(@crdt_type, crdt, {:del, ["nope"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_del)
      assert CRDT.value(@crdt_type, c1) == MapSet.new()
    end

    test "multiple elements, deletes always win" do
      crdt = new_crdt()
      {:ok, eff_add_a} = CRDT.downstream(@crdt_type, crdt, {:add, [:a]})
      {:ok, eff_add_b} = CRDT.downstream(@crdt_type, crdt, {:add, [:b]})
      {:ok, eff_del_a} = CRDT.downstream(@crdt_type, crdt, {:del, [:a]})
      {:ok, eff_del_b} = CRDT.downstream(@crdt_type, crdt, {:del, [:b]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_add_a)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_add_b)
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff_del_a)
      {:ok, c4} = CRDT.affect(@crdt_type, c3, eff_del_b)
      assert CRDT.value(@crdt_type, c4) == MapSet.new()
    end
  end
end
