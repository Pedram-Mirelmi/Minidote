defmodule Crdts.Set_AW_OB_Test do
  use ExUnit.Case, async: true

  alias Crdts.CRDT
  alias Crdts.Set_AW_OB

  @crdt_type Set_AW_OB

  # Utility: Create new CRDT
  defp new_crdt(), do: CRDT.new(@crdt_type)

  # Utility: Generate a labeled element as would Utility.generate_unique_id/0
  defp labeled(id \\ 1, el \\ :a) do
    {{{:some_node, "uuid"}, id}, el}
  end

  describe "initialization and value" do
    test "new returns an empty set" do
      crdt = new_crdt()
      assert CRDT.value(@crdt_type, crdt) == MapSet.new()
      assert crdt.adds == MapSet.new()
      assert crdt.dels == MapSet.new()
    end
  end

  describe "valid_update?/downstream/valid_effect?" do
    test "valid_update? accepts only {add, [term]} and {del, [term]}" do
      assert CRDT.valid_update?(@crdt_type, {:add, [:x]})
      assert CRDT.valid_update?(@crdt_type, {:del, ["foo"]})
      refute CRDT.valid_update?(@crdt_type, {:add, []})
      refute CRDT.valid_update?(@crdt_type, {:del, []})
      refute CRDT.valid_update?(@crdt_type, {:bogus, [1]})
    end

    test "downstream add produces labeled element (with Utility id)" do
      crdt = new_crdt()
      {:ok, {:add, {id, :hello}}} = CRDT.downstream(@crdt_type, crdt, {:add, [:hello]})
      assert is_tuple(id)
      assert elem(id, 0) == Utility.get_node_id() or is_atom(elem(elem(id, 0), 0))
      assert is_integer(elem(id, 1))
    end

    test "downstream del with nothing added returns empty matching" do
      crdt = new_crdt()
      {:ok, {:del, matching}} = CRDT.downstream(@crdt_type, crdt, {:del, [:not_here]})
      assert matching == MapSet.new()
    end

    test "downstream del after add returns matching set" do
      crdt = new_crdt()
      # Add an element (simulate the effect)
      {:ok, {:add, {id, :foo}}} = CRDT.downstream(@crdt_type, crdt, {:add, [:foo]})
      {:ok, crdt1} = CRDT.affect(@crdt_type, crdt, {:add, {id, :foo}})
      # Now delete
      {:ok, {:del, matching}} = CRDT.downstream(@crdt_type, crdt1, {:del, [:foo]})
      assert MapSet.member?(matching, {id, :foo})
    end

    test "valid_effect? for add/del cases" do
      assert CRDT.valid_effect?(@crdt_type, {:add, labeled(3, :x)})
      assert CRDT.valid_effect?(@crdt_type, {:del, MapSet.new([labeled(2, :y)])})
      refute CRDT.valid_effect?(@crdt_type, :bogus)
      refute CRDT.valid_effect?(@crdt_type, {:add, {123}})
      refute CRDT.valid_effect?(@crdt_type, {:del, [123]})
    end
  end

  describe "affect and merging" do
    test "affect can add and then delete an element" do
      crdt = new_crdt()
      {:ok, {:add, {id, :a}}} = CRDT.downstream(@crdt_type, crdt, {:add, [:a]})
      {:ok, crdt1} = CRDT.affect(@crdt_type, crdt, {:add, {id, :a}})
      assert CRDT.value(@crdt_type, crdt1) == MapSet.new([:a])

      # Delete it
      {:ok, {:del, matching}} = CRDT.downstream(@crdt_type, crdt1, {:del, [:a]})
      {:ok, crdt2} = CRDT.affect(@crdt_type, crdt1, {:del, matching})
      assert CRDT.value(@crdt_type, crdt2) == MapSet.new()
    end

    test "add, del, then add again gives correct add-wins behaviour" do
      crdt = new_crdt()

      # First add :b
      {:ok, {:add, {id1, :b}}} = CRDT.downstream(@crdt_type, crdt, {:add, [:b]})
      {:ok, crdt1} = CRDT.affect(@crdt_type, crdt, {:add, {id1, :b}})

      # Delete :b (should match id1)
      {:ok, {:del, matching1}} = CRDT.downstream(@crdt_type, crdt1, {:del, [:b]})
      {:ok, crdt2} = CRDT.affect(@crdt_type, crdt1, {:del, matching1})

      # Add :b again (creates a new id!)
      {:ok, {:add, {id2, :b}}} = CRDT.downstream(@crdt_type, crdt2, {:add, [:b]})
      {:ok, crdt3} = CRDT.affect(@crdt_type, crdt2, {:add, {id2, :b}})
      # Add-wins: it is present!
      assert CRDT.value(@crdt_type, crdt3) == MapSet.new([:b])
      # Both ids are in adds, only first in dels
      assert MapSet.member?(crdt3.adds, {id1, :b})
      assert MapSet.member?(crdt3.adds, {id2, :b})
      assert MapSet.member?(crdt3.dels, {id1, :b})
      refute MapSet.member?(crdt3.dels, {id2, :b})
    end

    test "deleting before any add is a no-op" do
      crdt = new_crdt()
      {:ok, {:del, matching}} = CRDT.downstream(@crdt_type, crdt, {:del, [:c]})
      assert matching == MapSet.new()
      {:ok, crdt2} = CRDT.affect(@crdt_type, crdt, {:del, matching})
      assert CRDT.value(@crdt_type, crdt2) == MapSet.new()
    end

    test "deleting one id does not remove other ids for same element" do
      crdt = new_crdt()
      # Add :foo twice (simulate from different nodes)
      id1 = {:node1, 1}
      id2 = {:node2, 2}
      elem = :foo
      {:ok, crdt1} = CRDT.affect(@crdt_type, crdt, {:add, {id1, elem}})
      {:ok, crdt2} = CRDT.affect(@crdt_type, crdt1, {:add, {id2, elem}})

      # Only delete id1
      {:ok, crdt3} = CRDT.affect(@crdt_type, crdt2, {:del, MapSet.new([{id1, elem}])})
      val = CRDT.value(@crdt_type, crdt3)
      assert MapSet.member?(val, elem)
      # Only if both ids are in dels will :foo disappear
      {:ok, crdt4} = CRDT.affect(@crdt_type, crdt3, {:del, MapSet.new([{id2, elem}])})
      assert CRDT.value(@crdt_type, crdt4) == MapSet.new()
    end

    test "idempotency: applying the same effect repeatedly does not change state" do
      crdt = new_crdt()
      {:ok, {:add, labeled1}} = CRDT.downstream(@crdt_type, crdt, {:add, [:x]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, {:add, labeled1})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, {:add, labeled1})
      assert c1 == c2
    end

    test "commutativity: adding two different ids for same element" do
      crdt = new_crdt()
      l1 = labeled(1, :e)
      l2 = labeled(2, :e)
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, {:add, l1})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, {:add, l2})
      {:ok, d1} = CRDT.affect(@crdt_type, crdt, {:add, l2})
      {:ok, d2} = CRDT.affect(@crdt_type, d1, {:add, l1})
      assert CRDT.equal?(@crdt_type, c2, d2)
    end

    test "associativity: applying add/del in different orders yields the same set" do
      crdt = new_crdt()
      l1 = labeled(1, :a)
      l2 = labeled(2, :a)
      l3 = labeled(3, :b)
      {:ok, s1} = CRDT.affect(@crdt_type, crdt, {:add, l1})
      {:ok, s2} = CRDT.affect(@crdt_type, s1, {:add, l2})
      {:ok, s3} = CRDT.affect(@crdt_type, s2, {:add, l3})
      {:ok, t1} = CRDT.affect(@crdt_type, crdt, {:add, l3})
      {:ok, t2} = CRDT.affect(@crdt_type, t1, {:add, l1})
      {:ok, t3} = CRDT.affect(@crdt_type, t2, {:add, l2})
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
      crdt = %Set_AW_OB{
        adds: MapSet.new([{labeled(1, :a)}, {labeled(2, :b)}]),
        dels: MapSet.new([{labeled(1, :a)}])
      }
      bin = CRDT.to_binary(crdt)
      assert is_binary(bin)
      {:ok, des} = CRDT.from_binary(bin)
      assert des == crdt
    end

    test "from_binary errors for non-CRDT binaries" do
      assert {:error, _} = CRDT.from_binary(<<1,2,3>>)
    end
  end

  describe "equal? contract" do
    test "equal? true for identical sets" do
      s1 = %Set_AW_OB{
        adds: MapSet.new([labeled(1, :a)]),
        dels: MapSet.new([labeled(1, :a)])
      }
      s2 = %Set_AW_OB{
        adds: MapSet.new([labeled(1, :a)]),
        dels: MapSet.new([labeled(1, :a)])
      }
      assert CRDT.equal?(@crdt_type, s1, s2)
    end

    test "equal? false for different adds or dels" do
      s1 = %Set_AW_OB{adds: MapSet.new([labeled(1, :a)]), dels: MapSet.new()}
      s2 = %Set_AW_OB{adds: MapSet.new([labeled(1, :a), labeled(2, :b)]), dels: MapSet.new()}
      refute CRDT.equal?(@crdt_type, s1, s2)
      s3 = %Set_AW_OB{adds: MapSet.new([labeled(1, :a)]), dels: MapSet.new([labeled(1, :b)])}
      refute CRDT.equal?(@crdt_type, s1, s3)
    end
  end

  describe "edge cases and regression" do
    test "adding and deleting elements with the same value but different ids" do
      crdt = new_crdt()
      l1 = labeled(1, "foo")
      l2 = labeled(2, "foo")
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, {:add, l1})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, {:add, l2})
      # Remove only l1
      {:ok, c3} = CRDT.affect(@crdt_type, c2, {:del, MapSet.new([l1])})
      assert CRDT.value(@crdt_type, c3) == MapSet.new(["foo"])
      # Now remove l2
      {:ok, c4} = CRDT.affect(@crdt_type, c3, {:del, MapSet.new([l2])})
      assert CRDT.value(@crdt_type, c4) == MapSet.new()
    end

    test "delete effect is a no-op for elements not present in adds" do
      crdt = new_crdt()
      l = labeled(99, :ghost)
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, {:del, MapSet.new([l])})
      assert CRDT.value(@crdt_type, c1) == MapSet.new()
    end
  end
end
