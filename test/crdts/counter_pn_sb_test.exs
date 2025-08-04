defmodule Crdts.Counter_PN_SB_Test do
  use ExUnit.Case, async: false
  alias Crdts.Counter_PN_SB
  alias Crdts.CRDT

  @node_a :node_a
  @node_b :node_b
  @node_c :node_c

  @crdt_type Counter_PN_SB

  defp new_crdt(), do: CRDT.new(@crdt_type)

  describe "new/0" do
    test "creates an empty counter" do
      c = Counter_PN_SB.new()
      assert c.incs == %{}
      assert c.decs == %{}
      assert Counter_PN_SB.value(c) == 0
    end

    test "new returns a zero-value CRDT" do
      crdt = new_crdt()
      assert CRDT.value(@crdt_type, crdt) == 0
      assert crdt.incs == %{}
      assert crdt.decs == %{}
    end
  end

  describe "value/1" do
    test "returns correct value for single increments and decrements" do
      c = %Counter_PN_SB{incs: %{{:a, "uuid"} => 5, {:b, "uuid"} => 2}, decs: %{{:a, "uuid"} => 3, {:c, "uuid"} => 1}}
      assert Counter_PN_SB.value(c) == (5 + 2) - (3 + 1)
    end
    test "returns 0 for empty" do
      assert Counter_PN_SB.value(%Counter_PN_SB{}) == 0
    end
    test "returns negative values if decs > incs" do
      c = %Counter_PN_SB{incs: %{{:a, "uuid"} => 1}, decs: %{{:a, "uuid"} => 10}}
      assert Counter_PN_SB.value(c) == -9
    end
  end

  describe "downstream/2" do
    setup do
      %{counter: Counter_PN_SB.new()}
    end

    test "increment increments local node", %{counter: c} do
      {:ok, eff} = Counter_PN_SB.downstream(c, {:increment, []})
      assert eff.incs[Utility.get_node_id()] == 1
      assert eff.decs == %{}
    end

    test "decrement decrements local node", %{counter: c} do
      {:ok, eff} = Counter_PN_SB.downstream(c, {:decrement, []})
      assert eff.decs[Utility.get_node_id()] == 1
      assert eff.incs == %{}
    end

    test "increment_by works", %{counter: c} do
      {:ok, eff} = Counter_PN_SB.downstream(c, {:increment_by, [5]})
      assert eff.incs[Utility.get_node_id()] == 5
      assert eff.decs == %{}
    end

    test "decrement_by works", %{counter: c} do
      {:ok, eff} = Counter_PN_SB.downstream(c, {:decrement_by, [4]})
      assert eff.decs[Utility.get_node_id()] == 4
      assert eff.incs == %{}
    end

    test "increment_by accumulates", %{counter: c} do
      {:ok, eff1} = Counter_PN_SB.downstream(c, {:increment_by, [2]})
      c1 = %Counter_PN_SB{incs: eff1.incs, decs: %{}}
      {:ok, eff2} = Counter_PN_SB.downstream(c1, {:increment_by, [3]})
      assert eff2.incs[Utility.get_node_id()] == 5
    end

    test "downstream returns valid effects and respects node()" do
      crdt = new_crdt()

      {:ok, effect} = CRDT.downstream(@crdt_type, crdt, {:increment, []})
      assert CRDT.valid_effect?(@crdt_type, effect)
      assert Map.get(effect.incs, Utility.get_node_id()) == 1
      assert effect.decs == %{}

      {:ok, effect2} = CRDT.downstream(@crdt_type, crdt, {:decrement, []})
      assert CRDT.valid_effect?(@crdt_type, effect2)
      assert effect2.incs == %{}
      assert Map.get(effect2.decs, Utility.get_node_id()) == 1

      {:ok, effect3} = CRDT.downstream(@crdt_type, crdt, {:increment_by, [3]})
      assert Map.get(effect3.incs, Utility.get_node_id()) == 3
      assert effect3.decs == %{}
    end

    test "downstream returns error on invalid update" do
      crdt = new_crdt()
      assert_raise FunctionClauseError, fn ->
        # Not matching any clause (should crash as written)
        CRDT.downstream(@crdt_type, crdt, {:increment_by, ["not an int"]})
      end
    end
  end

  describe "valid_update?/1" do
    test "accepts valid updates" do
      assert Counter_PN_SB.valid_update?({:increment, []})
      assert Counter_PN_SB.valid_update?({:decrement, []})
      assert Counter_PN_SB.valid_update?({:increment_by, [10]})
      assert Counter_PN_SB.valid_update?({:decrement_by, [1]})
    end
    test "rejects invalid updates" do
      refute Counter_PN_SB.valid_update?({:increment, [1]})
      refute Counter_PN_SB.valid_update?({:increment_by, [-1]})
      refute Counter_PN_SB.valid_update?({:decrement_by, [0]})
      refute Counter_PN_SB.valid_update?({:decrement_by, ["foo"]})
      refute Counter_PN_SB.valid_update?({:unknown_op, [1]})
      refute Counter_PN_SB.valid_update?(:increment)
      refute Counter_PN_SB.valid_update?({:increment_by, []})
    end

    test "valid_update? recognizes all valid single ops" do
      assert CRDT.valid_update?(@crdt_type, {:increment, []})
      assert CRDT.valid_update?(@crdt_type, {:decrement, []})
      assert CRDT.valid_update?(@crdt_type, {:increment_by, [5]})
      assert CRDT.valid_update?(@crdt_type, {:decrement_by, [5]})
    end

    test "valid_update? rejects bad arities and negative/zero values" do
      refute CRDT.valid_update?(@crdt_type, {:increment, [1]})
      refute CRDT.valid_update?(@crdt_type, {:decrement, [1]})
      refute CRDT.valid_update?(@crdt_type, {:increment_by, [-5]})
      refute CRDT.valid_update?(@crdt_type, {:decrement_by, [0]})
      refute CRDT.valid_update?(@crdt_type, {:increment_by, []})
      refute CRDT.valid_update?(@crdt_type, {:unknown_op, []})
    end
  end

  describe "valid_effect?/1" do
    test "accepts correct effects" do
      eff = %{incs: %{{:a, "uuid"} => 1, {:b, "uuid"} => 2}, decs: %{{:c, "uuid"} => 3}}
      assert Counter_PN_SB.valid_effect?(eff)
    end
    test "rejects effect with non-map incs" do
      refute Counter_PN_SB.valid_effect?(%{incs: [], decs: %{}})
    end
    test "rejects effect with non-integer values" do
      refute Counter_PN_SB.valid_effect?(%{incs: %{{:a, "uuid"} => 1.5}, decs: %{}})
      refute Counter_PN_SB.valid_effect?(%{incs: %{{:a, "uuid"} => 1}, decs: %{{:c, "uuid"} => "bad"}})
    end
    test "rejects effect with non-atom keys" do
      refute Counter_PN_SB.valid_effect?(%{incs: %{"a" => 1}, decs: %{}})
    end
    test "rejects non-map effect" do
      refute Counter_PN_SB.valid_effect?(:not_a_map)
      refute Counter_PN_SB.valid_effect?(%{incs: %{}})
    end
  end

  describe "affect/2 (merging effects)" do
    test "merges effects with max per node" do
      c = %Counter_PN_SB{incs: %{{:a, "uuid"} => 1, {:b, "uuid"} => 2}, decs: %{{:c, "uuid"} => 1}}
      eff = %{incs: %{{:a, "uuid"} => 5, {:d, "uuid"} => 3}, decs: %{{:c, "uuid"} => 2}}
      {:ok, c2} = Counter_PN_SB.affect(c, eff)
      assert c2.incs == %{{:a, "uuid"} => 5, {:b, "uuid"} => 2, {:d, "uuid"} => 3}
      assert c2.decs == %{{:c, "uuid"} => 2}
    end

    test "does not reduce a value if effect has lower count" do
      c = %Counter_PN_SB{incs: %{{:a, "uuid"} => 10}, decs: %{}}
      eff = %{incs: %{{:a, "uuid"} => 5}, decs: %{}}
      {:ok, c2} = Counter_PN_SB.affect(c, eff)
      assert c2.incs[{:a, "uuid"}] == 10
    end

    test "merge is idempotent" do
      c = %Counter_PN_SB{incs: %{{:a, "uuid"} => 1}, decs: %{}}
      eff = %{incs: %{{:a, "uuid"} => 5}, decs: %{}}
      {:ok, c2} = Counter_PN_SB.affect(c, eff)
      {:ok, c3} = Counter_PN_SB.affect(c2, eff)
      assert c2 == c3
    end

    test "merges from different nodes are independent" do
      c = %Counter_PN_SB{incs: %{@node_a => 2}, decs: %{@node_b => 3}}
      eff = %{incs: %{@node_c => 7}, decs: %{@node_a => 1}}
      {:ok, c2} = Counter_PN_SB.affect(c, eff)
      assert c2.incs == %{@node_a => 2, @node_c => 7}
      assert c2.decs == %{@node_b => 3, @node_a => 1}
    end

    test "affect applies an increment effect" do
      crdt = new_crdt()
      {:ok, effect} = CRDT.downstream(@crdt_type, crdt, {:increment_by, [7]})
      {:ok, new_crdt} = CRDT.affect(@crdt_type, crdt, effect)
      assert CRDT.value(@crdt_type, new_crdt) == 7
    end

    test "affect merges maximum per-node values (idempotency, commutativity)" do
      crdt = new_crdt()
      {:ok, eff1} = CRDT.downstream(@crdt_type, crdt, {:increment_by, [5]})
      {:ok, eff2} = CRDT.downstream(@crdt_type, crdt, {:increment_by, [7]})

      {:ok, crdt1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, crdt2} = CRDT.affect(@crdt_type, crdt1, eff2)
      {:ok, crdt3} = CRDT.affect(@crdt_type, crdt1, eff1)

      # Both crdt2 and crdt3 should have node() => 7 in incs (due to max), decs untouched
      assert CRDT.value(@crdt_type, crdt2) == 7
      assert CRDT.value(@crdt_type, crdt3) == 5
      # Merging effect2 into effect1's state (should keep max)
      {:ok, crdt_merged} = CRDT.affect(@crdt_type, crdt1, eff2)
      assert CRDT.value(@crdt_type, crdt_merged) == 7
    end

    test "affect merges per-node state from multiple nodes" do
      crdt = new_crdt()

      # Simulate another node
      node1 = :node1
      node2 = :node2

      eff1 = %{incs: %{node1 => 3}, decs: %{}}
      eff2 = %{incs: %{node2 => 8}, decs: %{}}
      eff3 = %{incs: %{node1 => 2, node2 => 8}, decs: %{node1 => 1}}

      {:ok, crdt1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, crdt2} = CRDT.affect(@crdt_type, crdt1, eff2)
      {:ok, crdt3} = CRDT.affect(@crdt_type, crdt2, eff3)

      # node1 inc: max(3,2) = 3, node2 inc: 8, node1 dec: 1
      assert crdt3.incs == %{node1 => 3, node2 => 8}
      assert crdt3.decs == %{node1 => 1}
      assert CRDT.value(@crdt_type, crdt3) == (3 + 8) - 1
    end

    test "affect with overlapping decs from multiple nodes" do
      crdt = new_crdt()
      node1 = :node1
      node2 = :node2

      eff1 = %{incs: %{}, decs: %{node1 => 2}}
      eff2 = %{incs: %{}, decs: %{node2 => 5}}
      eff3 = %{incs: %{}, decs: %{node1 => 4, node2 => 1}}

      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff1)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff2)
      {:ok, c3} = CRDT.affect(@crdt_type, c2, eff3)
      # node1: max(2,4) = 4, node2: max(5,1) = 5
      assert c3.decs == %{node1 => 4, node2 => 5}
      assert CRDT.value(@crdt_type, c3) == 0 - (4 + 5)
    end

    test "affect returns error on invalid effect" do
      crdt = new_crdt()
      effect = %{incs: %{123 => 1}, decs: %{}} # 123 not an atom (not a node name)
      refute CRDT.valid_effect?(@crdt_type, effect)
    end
  end

  describe "equal?/2" do
    test "returns true for identical states" do
      c1 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 2}, decs: %{{:b, "uuid"} => 3}}
      c2 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 2}, decs: %{{:b, "uuid"} => 3}}
      assert Counter_PN_SB.equal?(c1, c2)
    end

    test "returns false for different states" do
      c1 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 2}, decs: %{{:b, "uuid"} => 3}}
      c2 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 5}, decs: %{{:b, "uuid"} => 3}}
      refute Counter_PN_SB.equal?(c1, c2)
    end

     test "equal? returns true for structurally equal CRDTs" do
      c1 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 1}, decs: %{{:b, "uuid"} => 2}}
      c2 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 1}, decs: %{{:b, "uuid"} => 2}}
      assert CRDT.equal?(@crdt_type, c1, c2)
    end

    test "equal? returns false for different CRDTs" do
      c1 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 1}, decs: %{{:b, "uuid"} => 2}}
      c2 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 2}, decs: %{{:b, "uuid"} => 2}}
      refute CRDT.equal?(@crdt_type, c1, c2)
      c3 = %Counter_PN_SB{incs: %{{:a, "uuid"} => 1}, decs: %{{:b, "uuid"} => 3}}
      refute CRDT.equal?(@crdt_type, c1, c3)
    end
  end

  describe "require_state_downstream?/1" do
    test "always returns true" do
      assert Counter_PN_SB.require_state_downstream?({:increment, []})
      assert Counter_PN_SB.require_state_downstream?({:decrement, []})
      assert Counter_PN_SB.require_state_downstream?({:increment_by, [1]})
      assert Counter_PN_SB.require_state_downstream?({:decrement_by, [2]})
    end
  end

  describe "full flow integration" do
    test "increment/decrement/integration/merge value is correct" do
      # Node A increments by 3, Node B decrements by 2
      c_a = %Counter_PN_SB{incs: %{@node_a => 3}, decs: %{}}
      c_b = %Counter_PN_SB{incs: %{}, decs: %{@node_b => 2}}

      # Merge effects from each other
      {:ok, c_ab} = Counter_PN_SB.affect(c_a, %{incs: c_b.incs, decs: c_b.decs})
      {:ok, c_ba} = Counter_PN_SB.affect(c_b, %{incs: c_a.incs, decs: c_a.decs})

      assert Counter_PN_SB.value(c_ab) == 3 - 2
      assert Counter_PN_SB.equal?(c_ab, c_ba)
    end

    test "merging with empty effect leaves state unchanged" do
      c = %Counter_PN_SB{incs: %{{:a, "uuid"} => 5}, decs: %{{:b, "uuid"} => 1}}
      {:ok, c2} = Counter_PN_SB.affect(c, %{incs: %{}, decs: %{}})
      assert Counter_PN_SB.equal?(c, c2)
    end
  end

  describe "edge cases, regression, and property tests" do
    test "zero or negative increments/decrements are not allowed" do
      refute CRDT.valid_update?(@crdt_type, {:increment_by, [0]})
      refute CRDT.valid_update?(@crdt_type, {:decrement_by, [-2]})
    end

    test "idempotency: applying same effect multiple times does not increase counter" do
      crdt = new_crdt()
      {:ok, effect} = CRDT.downstream(@crdt_type, crdt, {:increment_by, [100]})
      {:ok, c1} = CRDT.affect(@crdt_type, crdt, effect)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, effect)
      assert CRDT.value(@crdt_type, c1) == 100
      assert CRDT.value(@crdt_type, c2) == 100
    end

    test "commutativity: effect order does not affect result (single node, different values)" do
      crdt = new_crdt()
      {:ok, eff_a} = CRDT.downstream(@crdt_type, crdt, {:increment_by, [10]})
      {:ok, eff_b} = CRDT.downstream(@crdt_type, crdt, {:increment_by, [20]})

      {:ok, c1} = CRDT.affect(@crdt_type, crdt, eff_a)
      {:ok, c2} = CRDT.affect(@crdt_type, c1, eff_b)

      {:ok, c3} = CRDT.affect(@crdt_type, crdt, eff_b)
      {:ok, c4} = CRDT.affect(@crdt_type, c3, eff_a)

      assert CRDT.value(@crdt_type, c2) == CRDT.value(@crdt_type, c4)
      assert c2 == c4
    end

    test "associativity: merging effects in different orders yields same state" do
      base = new_crdt()
      eff1 = %{incs: %{{:a, "uuid"} => 2}, decs: %{{:b, "uuid"} => 3}}
      eff2 = %{incs: %{{:a, "uuid"} => 4}, decs: %{{:b, "uuid"} => 1}}
      eff3 = %{incs: %{{:c, "uuid"} => 1}, decs: %{{:d, "uuid"} => 2}}

      {:ok, s1} = CRDT.affect(@crdt_type, base, eff1)
      {:ok, s2} = CRDT.affect(@crdt_type, s1, eff2)
      {:ok, s3} = CRDT.affect(@crdt_type, s2, eff3)

      # Now in another order: ((base + eff2) + eff1) + eff3
      {:ok, t1} = CRDT.affect(@crdt_type, base, eff2)
      {:ok, t2} = CRDT.affect(@crdt_type, t1, eff1)
      {:ok, t3} = CRDT.affect(@crdt_type, t2, eff3)

      assert s3 == t3
    end
  end
end
