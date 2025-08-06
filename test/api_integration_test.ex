defmodule CrdtServer.SingleServerIntegrationTest do
  use ExUnit.Case, async: false
  require Logger
  alias TestSupport.ClusterUtility
  alias MinidoteApi
  alias Crdts.{Counter_PN_OB, Set_AW_OB, Register_MV_OB, Set_DW_SB, Map_OR_OB}

  # Helper: generate valid keys for various types
  defp ctr_key(i), do: {<<"ctr#{i}">>, :counter_pn_ob, <<"bucket#{i}">>}
  defp set_aw_key(i), do: {<<"setaw#{i}">>, :set_aw_ob, <<"bucket#{i}">>}
  defp reg_key(i), do: {<<"reg#{i}">>, :register_mv_ob, <<"bucket#{i}">>}
  defp set_dw_key(i), do: {<<"setdw#{i}">>, :set_dw_sb, <<"bucket#{i}">>}
  defp map_key(i), do: {<<"map#{i}">>, :map_or_ob, <<"bucket#{i}">>}

  setup do
    :ok = ClusterUtility.start_minidote_on_this_node()
    on_exit(fn -> :ok = ClusterUtility.stop_minidote_on_this_node() end)
    :ok
  end

  # Basic CRDT initialization and default values
  describe "CRDT initialization and default reads" do
    test "new counter reads as 0, set as empty, register as []" do
      assert {:ok, [0]} = MinidoteApi.read_objects([ctr_key(1)])
      assert {:ok, [s]} = MinidoteApi.read_objects([set_aw_key(1)])
      assert MapSet.size(s) == 0
      assert {:ok, [r]} = MinidoteApi.read_objects([reg_key(1)])
      assert r == []
    end

    test "deep map returns empty nested structure" do
      assert {:ok, [m]} = MinidoteApi.read_objects([map_key(77)])
      assert m == %{}
    end
  end

  describe "Counter object: updates, atomicity, sequential and batch" do
    test "counter increments and decrements" do
      k = ctr_key(1)
      {:ok, [0]} = MinidoteApi.read_objects([k])
      {:ok, c1} = MinidoteApi.update_objects([{k, :increment_by, [10]}])
      {:ok, [10]} = MinidoteApi.read_objects([k], c1)
      {:ok, c2} = MinidoteApi.update_objects([{k, :decrement_by, [4]}], c1)
      {:ok, [6]} = MinidoteApi.read_objects([k], c2)
      {:ok, c3} = MinidoteApi.update_objects([{k, :increment, []}, {k, :decrement, []}], c2)
      {:ok, [6]} = MinidoteApi.read_objects([k], c3)
    end

    test "counter atomic batch updates" do
      k1 = ctr_key(1)
      k2 = ctr_key(2)
      batch = [
        {k1, :increment_by, [5]},
        {k2, :increment, []},
        {k2, :decrement_by, [2]},
        {k1, :decrement_by, [2]}
      ]
      {:ok, c} = MinidoteApi.update_objects(batch)
      assert {:ok, [3, -1]} = MinidoteApi.read_objects([k1, k2], c)
    end
  end

  describe "Set, Register, and mixed CRDT objects" do
    test "AW-Set basic add/remove, batch, idempotence" do
      k = set_aw_key(1)
      {:ok, c1} = MinidoteApi.update_objects([{k, :add, ["a"]}])
      {:ok, [s1]} = MinidoteApi.read_objects([k], c1)
      assert MapSet.member?(s1, "a")
      {:ok, c2} = MinidoteApi.update_objects([{k, :del, ["a"]}], c1)
      {:ok, [s2]} = MinidoteApi.read_objects([k], c2)
      refute MapSet.member?(s2, "a")
      # Remove again, should be idempotent
      {:ok, c3} = MinidoteApi.update_objects([{k, :del, ["a"]}], c2)
      {:ok, [s3]} = MinidoteApi.read_objects([k], c3)
      assert MapSet.size(s3) == 0
    end

    test "MV-Register set and multi-value after concurrent writes" do
      k = reg_key(1)
      {:ok, c1} = MinidoteApi.update_objects([{k, :set, ["v1"]}])
      {:ok, [reg1]} = MinidoteApi.read_objects([k], c1)
      assert reg1 == ["v1"]
      {:ok, c2} = MinidoteApi.update_objects([{k, :set, ["v2"]}], c1)
      {:ok, [reg2]} = MinidoteApi.read_objects([k], c2)
      assert Enum.member?(reg2, "v2")
      # simulate "concurrent" by using the old clock: both values should show up
      {:ok, c3} = MinidoteApi.update_objects([{k, :set, ["v3"]}], :ignore)
      {:ok, [reg3]} = MinidoteApi.read_objects([k], c3)
      assert Enum.any?(reg3, &(&1 in ["v2", "v3"]))
    end

    test "state-based set works: add, remove, batch" do
      k = set_dw_key(1)
      {:ok, c1} = MinidoteApi.update_objects([{k, :add, [42]}])
      {:ok, [s1]} = MinidoteApi.read_objects([k], c1)
      assert MapSet.member?(s1, 42)
      {:ok, c2} = MinidoteApi.update_objects([{k, :del, [42]}], c1)
      {:ok, [s2]} = MinidoteApi.read_objects([k], c2)
      refute MapSet.member?(s2, 42)
    end
  end

  describe "Nested Map CRDTs" do
    test "deeply nested maps with inner counters and sets" do
      mkey = map_key(1)
      # prepare inner keys (in value format for Map_OR_OB)
      inner_ctr = {:counter_pn_ob, "ctr"}
      inner_set = {:set_aw_ob, "set"}
      # Add counter at one level
      update1 = {:update, inner_ctr, {:increment_by, [10]}}
      # Add set at one level
      update2 = {:update, inner_set, {:add, [:foo]}}
      # Compose outer update
      batch = [
        {mkey, :update, [update1]},
        {mkey, :update, [update2]}
      ]
      {:ok, c} = MinidoteApi.update_objects(batch)
      {:ok, [m]} = MinidoteApi.read_objects([mkey], c)
      assert m[inner_ctr] == 10
      assert Enum.member?(m[inner_set], :foo)
    end
  end

  describe "Session guarantees: clock handoff and monotonicity" do
    test "clocks must progress monotonically and allow consistent chain of updates" do
      k = ctr_key(1)
      {:ok, c1} = MinidoteApi.update_objects([{k, :increment_by, [1]}], :ignore)
      {:ok, [1]} = MinidoteApi.read_objects([k], c1)
      {:ok, c2} = MinidoteApi.update_objects([{k, :increment_by, [2]}], c1)
      {:ok, [3]} = MinidoteApi.read_objects([k], c2)
      # Using old clock should not move state forward
      {:ok, c3} = MinidoteApi.update_objects([{k, :decrement_by, [2]}], c1)
      {:ok, [1]} = MinidoteApi.read_objects([k], c3)
    end
  end

  describe "Input validation, error, and edge handling" do
    test "invalid keys, malformed updates, empty lists" do
      bad_key = {:bad, :not_a_crdt, "bucket"}
      assert {:error, _} = MinidoteApi.read_objects([bad_key])
      assert {:error, _} = MinidoteApi.update_objects([{bad_key, :increment, []}])
      # Not a tuple
      assert {:error, _} = MinidoteApi.update_objects(["not a tuple"])
      # Empty
      assert {:error, _} = MinidoteApi.update_objects([])
    end

    test "malformed keys and operations are rejected" do
      k = ctr_key(10)
      # Non-existent operation
      assert {:error, _} = MinidoteApi.update_objects([{k, :not_op, []}])
      # Key not tuple
      assert {:error, _} = MinidoteApi.update_objects([{"not-a-tuple"}])
      # Key shape bad
      assert {:error, _} = MinidoteApi.update_objects([{"a", "b", "c"}])
    end

    test "empty read returns error" do
      assert {:error, _} = MinidoteApi.read_objects([])
    end
  end

  describe "Atomicity and consistency" do
    test "batch updates are all or nothing; no partial state visible" do
      k1 = ctr_key(100)
      k2 = ctr_key(101)
      # Invalid batch: one op is bogus
      batch = [
        {k1, :increment_by, [7]},
        {k2, :not_op, [3]}
      ]
      assert {:error, _} = MinidoteApi.update_objects(batch)
      # Both remain at zero
      assert {:ok, [0, 0]} = MinidoteApi.read_objects([k1, k2])
    end
  end

  describe "ClusterUtility process monitor" do
    test "system processes are alive" do
      # This uses your helper, but might be no-op for single node
      nodes = [Node.self()]
      CrdtServer.SingleCrdtServer.test_alive?(nodes)
    end
  end

end
