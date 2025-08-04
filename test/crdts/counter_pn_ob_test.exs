defmodule Crdts.Counter_PN_OB_Test do
  use ExUnit.Case, async: false
  alias Crdts.Counter_PN_OB
  alias Crdts.CRDT

  describe "new/0 and value/1" do
    test "initializes to 0" do
      counter = CRDT.new(Counter_PN_OB)
      assert CRDT.value(Counter_PN_OB, counter) == 0
    end
  end

  describe "valid_update?/1" do
    test "accepts valid updates" do
      assert CRDT.valid_update?(Counter_PN_OB, {:increment, []})
      assert CRDT.valid_update?(Counter_PN_OB, {:decrement, []})
      assert CRDT.valid_update?(Counter_PN_OB, {:increment_by, [5]})
      assert CRDT.valid_update?(Counter_PN_OB, {:decrement_by, [10]})
    end

    test "rejects invalid updates" do
      refute CRDT.valid_update?(Counter_PN_OB, {:increment, [1]})
      refute CRDT.valid_update?(Counter_PN_OB, {:decrement, [1]})
      refute CRDT.valid_update?(Counter_PN_OB, {:increment_by, ["5"]})
      refute CRDT.valid_update?(Counter_PN_OB, {:decrement_by, nil})
      refute CRDT.valid_update?(Counter_PN_OB, {:unknown_op, []})
    end
  end

  describe "downstream/2" do
    test "generates correct effects for valid operations" do
      assert CRDT.downstream(Counter_PN_OB, nil, {:increment, []}) == {:ok, 1}
      assert CRDT.downstream(Counter_PN_OB, nil, {:decrement, []}) == {:ok, -1}
      assert CRDT.downstream(Counter_PN_OB, nil, {:increment_by, [5]}) == {:ok, 5}
      assert CRDT.downstream(Counter_PN_OB, nil, {:decrement_by, [10]}) == {:ok, -10}
    end

    test "returns error for invalid operations" do
      assert {:error, _} = CRDT.downstream(Counter_PN_OB, nil, {:increment, [1]})
      assert {:error, _} = CRDT.downstream(Counter_PN_OB, nil, {:foo, []})
    end
  end

  describe "valid_effect?/1" do
    test "accepts integer effects" do
      assert CRDT.valid_effect?(Counter_PN_OB, 0)
      assert CRDT.valid_effect?(Counter_PN_OB, -100)
      assert CRDT.valid_effect?(Counter_PN_OB, 42)
    end

    test "rejects non-integer effects" do
      refute CRDT.valid_effect?(Counter_PN_OB, nil)
      refute CRDT.valid_effect?(Counter_PN_OB, "1")
      refute CRDT.valid_effect?(Counter_PN_OB, [1])
    end
  end

  describe "affect/2" do
    test "applies effect correctly" do
      counter = %Counter_PN_OB{value: 10}
      assert {:ok, %Counter_PN_OB{value: 11}} = CRDT.affect(Counter_PN_OB, counter, 1)
      assert {:ok, %Counter_PN_OB{value: 5}} = CRDT.affect(Counter_PN_OB, counter, -5)
    end

    test "fails on invalid effect or counter" do
      assert {:error, _} = CRDT.affect(Counter_PN_OB, %Counter_PN_OB{value: 0}, :bad_effect)
      assert {:error, _} = CRDT.affect(Counter_PN_OB, %{}, 5)
    end
  end

  describe "require_state_downstream?/1" do
    test "always returns false" do
      assert CRDT.require_state_downstream?(Counter_PN_OB, {:increment, []}) == false
      assert CRDT.require_state_downstream?(Counter_PN_OB, {:decrement_by, [10]}) == false
    end
  end

  describe "replica convergence with shared effects" do
    test "increment effect applied to both counters results in equal state" do
      c1 = CRDT.new(Counter_PN_OB)
      c2 = CRDT.new(Counter_PN_OB)

      {:ok, effect} = CRDT.downstream(Counter_PN_OB, c1, {:increment, []})

      {:ok, c1_updated} = CRDT.affect(Counter_PN_OB, c1, effect)
      {:ok, c2_updated} = CRDT.affect(Counter_PN_OB, c2, effect)

      assert CRDT.equal?(Counter_PN_OB, c1_updated, c2_updated)
      assert CRDT.value(Counter_PN_OB, c1_updated) == 1
      assert CRDT.value(Counter_PN_OB, c2_updated) == 1
    end

    test "multiple effects applied on both replicas in same order" do
      c1 = CRDT.new(Counter_PN_OB)
      c2 = CRDT.new(Counter_PN_OB)

      {:ok, e1} = CRDT.downstream(Counter_PN_OB, c1, {:increment_by, [5]})
      {:ok, e2} = CRDT.downstream(Counter_PN_OB, c1, {:decrement_by, [3]})
      {:ok, e3} = CRDT.downstream(Counter_PN_OB, c1, {:increment, []})

      {:ok, c1} = CRDT.affect(Counter_PN_OB, c1, e1)
      {:ok, c1} = CRDT.affect(Counter_PN_OB, c1, e2)
      {:ok, c1} = CRDT.affect(Counter_PN_OB, c1, e3)

      {:ok, c2} = CRDT.affect(Counter_PN_OB, c2, e1)
      {:ok, c2} = CRDT.affect(Counter_PN_OB, c2, e2)
      {:ok, c2} = CRDT.affect(Counter_PN_OB, c2, e3)

      assert CRDT.equal?(Counter_PN_OB, c1, c2)
      assert CRDT.value(Counter_PN_OB, c1) == 3
      assert CRDT.value(Counter_PN_OB, c2) == 3
    end

    test "different local histories with same net effect converge" do
      c1 = CRDT.new(Counter_PN_OB)
      {:ok, e1} = CRDT.downstream(Counter_PN_OB, c1, {:increment_by, [5]})
      {:ok, e2} = CRDT.downstream(Counter_PN_OB, c1, {:decrement_by, [2]})
      {:ok, c1} = CRDT.affect(Counter_PN_OB, c1, e1)
      {:ok, c1} = CRDT.affect(Counter_PN_OB, c1, e2)

      c2 = CRDT.new(Counter_PN_OB)
      {:ok, e3} = CRDT.downstream(Counter_PN_OB, c2, {:increment_by, [3]})
      {:ok, c2} = CRDT.affect(Counter_PN_OB, c2, e3)

      assert CRDT.equal?(Counter_PN_OB, c1, c2)
      assert CRDT.value(Counter_PN_OB, c1) == 3
      assert CRDT.value(Counter_PN_OB, c2) == 3
    end
  end
end
