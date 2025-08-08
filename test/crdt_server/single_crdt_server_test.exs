defmodule CrdtServer.SingleCrdtServer do
  use ExUnit.Case, async: false
  require Logger
  alias TestSupport.ClusterUtility
  alias MinidoteApi
  alias Crdts.Counter_PN_OB

  defp key(i), do: {<<"k#{i}">>, :counter_pn_ob, <<"b#{i}">>}

  setup_all do
    Logger.debug("Testing single crdt server started")
    on_exit(fn ->
      Logger.debug("Testing single crdt server finished")
      :ok
    end)
  end

  setup do
    # Ensure a clean start for each test
    :ok = ClusterUtility.start_minidote_on_this_node()
    on_exit(fn ->
      :ok = ClusterUtility.stop_minidote_on_this_node()
    end)
    :ok
  end

  test "t1" do
    :ok = ClusterUtility.start_minidote_on_this_node()
    :ok = ClusterUtility.stop_minidote_on_this_node()
  end

  describe "basic single-key functionality" do
    test "reads from empty key returns 0, can increment" do
      k = key(1)
      assert {:ok, [0], c} = MinidoteApi.read_objects([k])

      assert {:ok, c} = MinidoteApi.update_objects([{k, :increment, []}], :ignore)
      assert {:ok, [1], c} = MinidoteApi.read_objects([k], c)
    end

    test "multiple increments and decrements" do
      k = key(2)
      assert {:ok, c} = MinidoteApi.update_objects([{k, :increment_by, [10]}], :ignore)
      assert {:ok, c} = MinidoteApi.update_objects([{k, :decrement_by, [3]}], :ignore)
      assert {:ok, [7], c} = MinidoteApi.read_objects([k], c)
    end
  end

  describe "multiple keys and batch operations" do
    test "batch update and batch read" do
      k1 = key(1)
      k2 = key(2)
      k3 = key(3)

      batch = [
        {k1, :increment_by, [5]},
        {k2, :increment, []},
        {k2, :decrement_by, [2]},
        {k3, :increment_by, [99]}
      ]

      assert {:ok, c} = MinidoteApi.update_objects(batch, :ignore)
      assert {:ok, [5, -1, 99], c} = MinidoteApi.read_objects([k1, k2, k3], c)
    end

    test "state evolves correctly over many updates and reads" do
      k1 = key(1)
      k2 = key(2)
      assert {:ok, c} = MinidoteApi.update_objects([{k1, :increment_by, [10]}], :ignore)
      assert {:ok, c} = MinidoteApi.update_objects([{k2, :increment, []}], c)
      Process.sleep(100) # Ensure state is settled
      assert {:ok, [10, 1], c} = MinidoteApi.read_objects([k1, k2])

      assert {:ok, c} = MinidoteApi.update_objects([{k1, :decrement_by, [4]}, {k2, :decrement, []}], c)
      assert {:ok, [6, 0], c} = MinidoteApi.read_objects([k1, k2], c)

      # check order does not matter
      assert {:ok, [0, 6], c} = MinidoteApi.read_objects([k2, k1])
    end
  end

  describe "clock behavior" do
    test "update returns new clock, which can be passed to next call" do
      k = key(1)
      {:ok, clock1} = MinidoteApi.update_objects([{k, :increment_by, [100]}], :ignore)
      assert is_map(clock1) or is_struct(clock1) # vector clock

      {:ok, [100], c} = MinidoteApi.read_objects([k], clock1)
      {:ok, clock2} = MinidoteApi.update_objects([{k, :decrement_by, [50]}], clock1)
      assert {:ok, [50], c} = MinidoteApi.read_objects([k], clock2)
    end
  end

  describe "error handling and input validation" do
    test "rejects invalid keys" do
      bad_key = {:bad, :not_a_crdt, "bucket"}
      assert {:error, _} = MinidoteApi.read_objects([bad_key])
      assert {:error, _} = MinidoteApi.update_objects([{bad_key, :increment, []}])
    end

    test "rejects invalid update operations" do
      k = key(1)
      assert {:error, _} = MinidoteApi.update_objects([{k, :not_op, []}])
      assert {:error, _} = MinidoteApi.update_objects([{"wrong", :increment, []}])
    end

    test "rejects empty/invalid update lists" do
      assert {:error, _} = MinidoteApi.update_objects(["not a tuple"])
      assert {:error, _} = MinidoteApi.update_objects([])
    end
  end

  describe "integration: mix of batch and single ops, interleaved reads" do
    test "complex state evolution" do
      k1 = key(1)
      k2 = key(2)
      k3 = key(3)

      # batch update, all at once
      assert {:ok, c} = MinidoteApi.update_objects([
        {k1, :increment_by, [2]},
        {k2, :increment_by, [3]},
        {k3, :increment, []}
      ])
      assert {:ok, [2, 3, 1], c} = MinidoteApi.read_objects([k1, k2, k3], c)

      # single updates interleaved with reads
      assert {:ok, c} = MinidoteApi.update_objects([{k1, :decrement_by, [1]}])
      assert {:ok, [1, 3, 1], c} = MinidoteApi.read_objects([k1, k2, k3], c)
      assert {:ok, c} = MinidoteApi.update_objects([{k2, :decrement, []}])
      assert {:ok, [1, 2, 1], c} = MinidoteApi.read_objects([k1, k2, k3], c)

      # batch with some new and some existing keys
      assert {:ok, c} = MinidoteApi.update_objects([
        {k1, :increment_by, [10]},
        {k3, :decrement_by, [1]},
        {key(4), :increment_by, [7]}
      ])
      assert {:ok, [11, 2, 0, 7], c} = MinidoteApi.read_objects([k1, k2, k3, key(4)], c)
    end
  end


  def test_alive?(nodes) do
    Enum.each(nodes, fn node ->
      assert nil != :rpc.call(node, Process, :whereis, [:ll_p]), "on node #{inspect(node)}"
      # Logger.debug("ll_p on node #{inspect(node)}: #{inspect(result)}")
      assert nil != :rpc.call(node, Process, :whereis, [:beb_p]), "on node #{inspect(node)}"
      assert nil != :rpc.call(node, Process, :whereis, [:rb_p]), "on node #{inspect(node)}"
      assert nil != :rpc.call(node, Process, :whereis, [:rcob_p]), "on node #{inspect(node)}"
      assert nil != :rpc.call(node, Process, :whereis, [:crdt_p]), "on node #{inspect(node)}"


      assert nil != :rpc.call(node, Process, :whereis, [:p_monitor]), "on node #{inspect(node)}"

      assert nil != :rpc.call(node, Process, :whereis, [:relay_gen]), "on node #{inspect(node)}"

      assert :rpc.call(node, TestSupport.ProcessMonitor, :check_system, []), "on node #{inspect(node)}"
    end)
  end

end
