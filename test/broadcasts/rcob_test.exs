defmodule Broadcasts.RCOBTest do
  alias TestSupport.RelayGen
  alias Utility.VectorClock
  alias MinidoteTest.Support.BroadcastTestHelper
  alias Broadcasts.RCOB
  require Logger
  use ExUnit.Case, async: false

  # @moduletag :skip

  @nodes 5

  setup_all do
    Process.sleep(500)
    BroadcastTestHelper.start_up(@nodes, "rcob")
  end

  # @tag :skip
  test "test connectivity", %{nodes: nodes} do
    other_node = List.first(nodes)
    :rpc.call(other_node, Minidote.Test, :test2, [])
    {:ok, pid} = :rpc.call(other_node, DummyGen, :start, [])
    assert GenServer.call(pid, {:alive?}) == {:alive!}
  end

  # @tag :skip
  test "test rcob-broadcast from manager", %{nodes: nodes} do
    test_alive?([node() | nodes])
    BroadcastTestHelper.run_broadcast(
      RCOB,
      node(),
      nodes,
      :rcob_deliver,
      "rcob manager test msg text",
      :rcob_delivered!
    )
  end

  # @tag :skip
  test "test rcob-broadcast from a slave", %{nodes: nodes} do
    test_alive?([node() | nodes])
    [slave | remaining_nodes] = nodes
    receiver_nodes = [node() | remaining_nodes]
    BroadcastTestHelper.run_broadcast(
      RCOB,
      slave,
      receiver_nodes,
      :rcob_deliver,
      "rcob slave test msg text",
      :rcob_delivered!
    )
  end

  # @tag :skip
  @tag timeout: :infinity
  test "causality", %{nodes: slaves} do
    Logger.info("Causality test started, it's a stress test and can take a while!")
    nodes = [node() | slaves]
    n_nodes = length(nodes)
    n_relay = 5
    n_init_msgs = n_nodes # one per node (for example)


    subscription = {:gen, :relay_gen}
    Enum.each(nodes, fn node ->
      :rpc.call(node, RelayGen, :initialize_causal_relay, [n_nodes, n_relay, n_init_msgs])
      :rpc.call(node, RCOB, :subscribe, [subscription, :rcob_deliver])
    end)

    test_alive?(nodes)
    # Process.sleep(100)

    Enum.each(1..n_init_msgs, fn i ->
      node = Enum.at(nodes, Integer.mod(i, n_nodes))
      :rpc.call(node, RCOB, :broadcast, [{<<"#{node}_#{i}">>, VectorClock.new(), 0}])
    end)

    Logger.info("Instructed all nodes to broadcast msgs")


    test_alive?(nodes)
    # Logger.debug("all nodes should have broadcasted their msgs and all alive!")

    Logger.info("Starting to check causality on nodes' histories, this waits until all broadcasts are delivered")
    Enum.each(nodes, fn node ->
      node_history = :rpc.call(node, RelayGen, :get_msgs_received, [], :infinity)
      Logger.info("Received history from node #{inspect(node)}")
      # Logger.debug("msgs_received_reversed: #{inspect(node_history)} from node #{inspect(node)}")
      Enum.each(node_history, fn {id, msgs_from_this_id} ->
        Enum.chunk_every(msgs_from_this_id, 2, 1, :discard)
        |>
        Enum.each(fn [vc2, vc1] ->
          refute VectorClock.leq(vc2, vc1), "Causality violated for msg #{inspect(vc1)} and #{inspect(vc2)} on node #{inspect(node)}"
        end)
      end)
    end)
  end

  def test_alive?(nodes) do
    Enum.each(nodes, fn node ->
      assert nil != :rpc.call(node, Process, :whereis, [:ll_p])
      # Logger.debug("ll_p on node #{inspect(node)}: #{inspect(result)}")
      assert nil != :rpc.call(node, Process, :whereis, [:beb_p])
      # Logger.debug("beb_p on node #{inspect(node)}: #{inspect(result)}")
      assert nil != :rpc.call(node, Process, :whereis, [:rb_p])
      # Logger.debug("rb_p on node #{inspect(node)}: #{inspect(result)}")
      assert nil != :rpc.call(node, Process, :whereis, [:rcob_p])
      # Logger.debug("rcob_p on node #{inspect(node)}: #{inspect(result)}")
      assert nil != :rpc.call(node, Process, :whereis, [:p_monitor])

      assert nil != :rpc.call(node, Process, :whereis, [:relay_gen])

      assert :rpc.call(node, TestSupport.ProcessMonitor, :check_system, [])
    end)
  end

end
