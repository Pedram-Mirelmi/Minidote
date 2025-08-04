defmodule Crdts.Register_MV_OB_Test do
  use ExUnit.Case, async: true

  alias Utility.VectorClock
  alias Crdts.CRDT
  alias Crdts.Register_MV_OB

  @crdt_type Register_MV_OB


  # For realistic use, your Utility.VectorClock should provide these methods.

  # Helper to create a new CRDT (with dummy VectorClock if not available)
  defp new_crdt() do
    try do
      CRDT.new(@crdt_type)
    rescue
      UndefinedFunctionError -> %Register_MV_OB{values: [], vc: VectorClock.new()}
    end
  end

  defp new_vc(map \\ %{}), do: %VectorClock{v: map}

  describe "initialization and value" do
    test "new returns nil value, empty state" do
      crdt = new_crdt()
      assert CRDT.value(@crdt_type, crdt) == []
      assert crdt.values == []
    end
  end

  describe "valid_update?/downstream/valid_effect?" do
    test "valid_update? accepts {:set, [val]} and rejects others" do
      assert CRDT.valid_update?(@crdt_type, {:set, [5]})
      refute CRDT.valid_update?(@crdt_type, {:set, []})
      refute CRDT.valid_update?(@crdt_type, {:set, [1, 2]})
      refute CRDT.valid_update?(@crdt_type, {:bogus, [1]})
    end

    test "downstream returns {value, VectorClock} effect" do
      crdt = new_crdt()
      {:ok, {val, vc}} = CRDT.downstream(@crdt_type, crdt, {:set, ["abc"]})
      assert val == "abc"
      assert is_map(vc) or is_struct(vc)
    end

    test "valid_effect? accepts only {val, VectorClock} tuples" do
      crdt = new_crdt()
      {:ok, eff} = CRDT.downstream(@crdt_type, crdt, {:set, [1]})
      assert CRDT.valid_effect?(@crdt_type, eff)
      refute CRDT.valid_effect?(@crdt_type, :bad)
      refute CRDT.valid_effect?(@crdt_type, {1, :not_a_clock})
    end

     test "valid_update? allows only {:set, [val]}" do
      assert CRDT.valid_update?(@crdt_type, {:set, [42]})
      refute CRDT.valid_update?(@crdt_type, {:set, []})
      refute CRDT.valid_update?(@crdt_type, {:bogus, [1]})
      refute CRDT.valid_update?(@crdt_type, {:set, [1,2]})
    end

    test "downstream returns correct effect with incremented clock" do
      crdt = new_crdt()
      {:ok, {val, vc}} = CRDT.downstream(@crdt_type, crdt, {:set, [:x]})
      assert val == :x
      assert is_struct(vc, VectorClock)
      assert VectorClock.get(vc, Utility.get_node_id()) == 1
    end

    test "valid_effect? recognizes only {value, %VectorClock{}}" do
      assert CRDT.valid_effect?(@crdt_type, {:foo, %VectorClock{}})
      refute CRDT.valid_effect?(@crdt_type, {123, %{}})
      refute CRDT.valid_effect?(@crdt_type, {123, :bad})
      refute CRDT.valid_effect?(@crdt_type, 123)
      refute CRDT.valid_effect?(@crdt_type, nil)
    end
  end

  describe "affect and merging" do
    test "first set replaces nil, value is singleton list" do
      crdt = new_crdt()
      {:ok, eff} = CRDT.downstream(@crdt_type, crdt, {:set, [42]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff)
      # Should be a singleton list with 42
      assert CRDT.value(@crdt_type, c1) == [42]
    end

    test "concurrent sets result in both values present" do
      crdt = new_crdt()
      # Simulate two concurrent sets with different vector clocks
      eff1 = {"A", %VectorClock{v: %{n1: 1}}}
      eff2 = {"B", %VectorClock{v: %{n2: 1}}}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff2)
      vals = CRDT.value(@crdt_type, c2)
      assert Enum.sort(vals) == Enum.sort(["A", "B"])
    end

    test "happens-before overwrites previous value" do
      crdt = new_crdt()
      # Set value with vector clock vc1
      eff1 = {"First", %VectorClock{v: %{n: 1}}}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff1)
      # Now do set with vector clock vc2 > vc1
      eff2 = {"Second", %VectorClock{v: %{n: 2}}}
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff2)
      # Should have only "Second"
      assert CRDT.value(@crdt_type, c2) == ["Second"]
    end

    test "obsolete effect (older vector clock) does not overwrite newer" do
      crdt = new_crdt()
      eff1 = {"A", %VectorClock{v: %{a: 2}}}
      eff2 = {"B", %VectorClock{v: %{a: 3}}}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff2)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff1)
      # Should remain as "B"
      assert CRDT.value(@crdt_type, c2) == ["B"]
    end

    test "merging two concurrent registers results in both values" do
      crdt1 = new_crdt()
      crdt2 = new_crdt()
      eff1 = {"A", %VectorClock{v: %{x: 1}}}
      eff2 = {"B", %VectorClock{v: %{y: 1}}}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt1, eff1)
      {:ok, c2} = CRDT.affect(@crdt_type, crdt2, eff2)
      # Merge: c1's effect into c2
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff1)
      vals = CRDT.value(@crdt_type, c3)
      assert Enum.sort(vals) == Enum.sort(["A", "B"])
    end

    test "idempotency: repeated effect does not duplicate values" do
      crdt = new_crdt()
      eff = {"foo", %VectorClock{v: %{n: 1}}}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff)
      assert c1 == c2
    end

    test "commutativity: effect order does not matter (concurrent)" do
      crdt = new_crdt()
      eff1 = {"A", %VectorClock{v: %{a: 1}}}
      eff2 = {"B", %VectorClock{v: %{b: 1}}}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff2)
      {:ok, d1} = CRDT.affect(@crdt_type, crdt, eff2)
      {:ok, d2} = CRDT.affect(@crdt_type, d1, eff1)
      assert Enum.sort(CRDT.value(@crdt_type, c2)) == Enum.sort(CRDT.value(@crdt_type, d2))
    end

    test "affect updates value and merges vector clocks on new effect" do
      crdt = new_crdt()
      {:ok, {v1, vc1}} = CRDT.downstream(@crdt_type, crdt, {:set, ["foo"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, {v1, vc1})

      assert CRDT.value(@crdt_type, c1) == ["foo"]
      assert VectorClock.get(c1.vc, Utility.get_node_id()) == 1
      assert [{val, clock}] = c1.values
      assert val == "foo"
      assert VectorClock.get(clock, Utility.get_node_id()) == 1
    end

    test "affect does nothing if effect's vc is less than or equal to current vc" do
      # Effect with old clock: should not update
      vc = VectorClock.increment(VectorClock.new(), Utility.get_node_id())
      crdt = %Register_MV_OB{values: [{"old", vc}], vc: vc}
      # Now try to affect with {new_val, vc} (equal clock)
      assert {:ok, crdt2} = CRDT.affect(@crdt_type, crdt, {"new", vc})
      assert crdt2 == crdt
    end

    test "affect resolves concurrent updates to multi-value register" do
      node1 = :node1
      node2 = :node2

      vc1 = new_vc(%{node1 => 2, node2 => 0})
      vc2 = new_vc(%{node1 => 1, node2 => 3})

      crdt = new_crdt()
      # Simulate two concurrent sets
      c1 = %Register_MV_OB{values: [{"A", vc1}], vc: vc1}
      c2 = %Register_MV_OB{values: [{"B", vc2}], vc: vc2}

      # Merging: effect with a new value and clock that is concurrent with the other
      merged_vc = VectorClock.merge(vc1, vc2)
      # Affect crdt1 with c2's value and clock (should keep both)
      {:ok, merged1} = CRDT.affect(@crdt_type, c1, {"B", vc2})
      vals = Enum.sort(CRDT.value(@crdt_type, merged1))
      assert vals == ["A", "B"]
      # Both values should be present, with merged vc
      assert merged1.vc == merged_vc

      # Now affect c2 with c1's value/clock (should be commutative)
      {:ok, merged2} = CRDT.affect(@crdt_type, c2, {"A", vc1})
      assert Enum.sort(CRDT.value(@crdt_type, merged2)) == ["A", "B"]
      assert merged2.vc == merged_vc
      assert CRDT.equal?(@crdt_type, merged1, merged2)
    end

    test "affect drops overwritten (non-concurrent) old values" do
      # If effect's VC is strictly newer, old values get removed
      node1 = :n1
      old_vc = new_vc(%{node1 => 1})
      new_vc = new_vc(%{node1 => 2})
      crdt = %Register_MV_OB{values: [{"old", old_vc}], vc: old_vc}
      # Now apply strictly newer set
      {:ok, c2} = CRDT.affect(@crdt_type, crdt, {"new", new_vc})
      assert CRDT.value(@crdt_type, c2) == ["new"]
      assert c2.vc == new_vc
    end

    test "idempotency: applying same effect repeatedly does not change register" do
      crdt = new_crdt()
      {:ok, {v, vc}} = CRDT.downstream(@crdt_type, crdt, {:set, ["same"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, {v, vc})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, {v, vc})
      assert c1 == c2
    end

    test "commutativity/associativity: merging concurrent effects in any order yields same state" do
      n1 = :n1
      n2 = :n2
      vc1 = new_vc(%{n1 => 2, n2 => 0})
      vc2 = new_vc(%{n1 => 0, n2 => 3})
      v1 = {"A", vc1}
      v2 = {"B", vc2}
      crdt = new_crdt()
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, v1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, v2)
      {:ok, d1} = CRDT.affect(@crdt_type, crdt, v2)
      {:ok, d2} = CRDT.affect(@crdt_type, d1, v1)
      assert Enum.sort(CRDT.value(@crdt_type, c2)) == Enum.sort(CRDT.value(@crdt_type, d2))
      assert c2.vc == d2.vc
    end
  end

  describe "require_state_downstream?" do
    test "always returns true" do
      assert CRDT.require_state_downstream?(@crdt_type, {:set, [1]})
    end
  end

  describe "serialization" do
    test "to_binary/from_binary roundtrip" do
      crdt = %Register_MV_OB{values: [{"a", %VectorClock{v: %{n: 1}}}], vc: %VectorClock{v: %{n: 1}}}
      bin = CRDT.to_binary(crdt)
      assert is_binary(bin)
      {:ok, des} = CRDT.from_binary(bin)
      assert des == crdt
    end
  end

  describe "equal? contract" do
    test "equal? is true for structurally equal" do
      c1 = %Register_MV_OB{values: [{"a", %VectorClock{v: %{n: 1}}}], vc: %VectorClock{v: %{n: 1}}}
      c2 = %Register_MV_OB{values: [{"a", %VectorClock{v: %{n: 1}}}], vc: %VectorClock{v: %{n: 1}}}
      assert CRDT.equal?(@crdt_type, c1, c2)
    end

    test "equal? is false for different values/vcs" do
      c1 = %Register_MV_OB{values: [{"a", %VectorClock{v: %{n: 1}}}], vc: %VectorClock{v: %{n: 1}}}
      c2 = %Register_MV_OB{values: [{"b", %VectorClock{v: %{n: 1}}}], vc: %VectorClock{v: %{n: 1}}}
      refute CRDT.equal?(@crdt_type, c1, c2)
      c3 = %Register_MV_OB{values: [{"a", %VectorClock{v: %{n: 1}}}], vc: %VectorClock{v: %{n: 2}}}
      refute CRDT.equal?(@crdt_type, c1, c3)
    end
  end

  describe "edge cases" do
    test "nil is returned for empty register" do
      crdt = new_crdt()
      assert CRDT.value(@crdt_type, crdt) == []
    end
    test "can store various types" do
      crdt = new_crdt()
      {:ok, eff1} = CRDT.downstream(@crdt_type, crdt, {:set, [123]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, eff2} = CRDT.downstream(@crdt_type, c1, {:set, ["foo"]})
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff2)
      assert Enum.sort(CRDT.value(@crdt_type, c2)) == Enum.sort(["foo"])
    end

     test "nil value for empty register" do
      crdt = new_crdt()
      assert CRDT.value(@crdt_type, crdt) == []
    end

    test "after a set, value is a list" do
      crdt = new_crdt()
      {:ok, {val, vc}} = CRDT.downstream(@crdt_type, crdt, {:set, ["hi"]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, {val, vc})
      assert is_list(CRDT.value(@crdt_type, c1))
      assert CRDT.value(@crdt_type, c1) == ["hi"]
    end

    test "merging effect with unrelated vector clock adds a value" do
      crdt = new_crdt()
      # Simulate a set from another node with disjoint clock
      n1 = :n1
      n2 = :n2
      eff1 = {"A", new_vc(%{n1 => 1})}
      eff2 = {"B", new_vc(%{n2 => 1})}
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff2)
      assert Enum.sort(CRDT.value(@crdt_type, c2)) == ["A", "B"]
      assert c2.vc == new_vc(%{n1 => 1, n2 => 1})
    end
  end
end
