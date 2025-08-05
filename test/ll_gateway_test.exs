defmodule LinkLayer.LLGatewayTest do
  require Logger
  use ExUnit.Case, async: false
  alias MinidoteTest.Support.BroadcastTestHelper
  alias LinkLayer.LLGateway

  # @moduletag :skip
  @nodes 1

  # @tag :skip
  setup_all do
    BroadcastTestHelper.start_up(@nodes, "ll")
  end

  # @tag :skip
  test "test connectivity", %{nodes: nodes} do
    # Logger.info("Testing connectivity")
    other_node = List.first(nodes)
    :rpc.call(other_node, Minidote.Test, :test2, [])
    {:ok, pid} = :rpc.call(other_node, DummyGen, :start, [])
    assert GenServer.call(pid, {:alive?}) == {:alive!}
    test_alive?([node() | nodes])
    # Logger.info("Connectivity test passed")
  end

  # @tag :skip
  test "test pg group" do
    n = length(:pg.get_members(:md_ll_group))
    assert n != 1
  end

  # @tag :skip
  test "test gateway", %{nodes: nodes} do
    BroadcastTestHelper.run_broadcast(
      LLGateway,
      node(),
      nodes,
      :ll_deliver,
      "ll test msg text",
      :ll_delivered!
    )
  end

  # @tag :skip
  test "test pg monitor", %{nodes: nodes} do
    group_name = Application.get_env(:minidote, :ll_pg_group)
    parent = self()
    fun = fn msg ->
      send(parent, msg)
    end
    subscription = {:fn, fun}
    LLGateway.subscribe(subscription, :cluster_topology_topic)
    :pg.join(:global, group_name, self())
    receive do
      {:join, group, [pid]} ->
        assert group == group_name
        assert pid == self()
    end
    :pg.leave(:global, group_name, self())
    receive do
      {:leave, group, [pid]} ->
        assert group == group_name
        assert pid == self()
    end
  end

  def test_alive?(nodes) do
    Enum.each(nodes, fn node ->
      assert nil != :rpc.call(node, Process, :whereis, [:ll_p]), "on node #{inspect(node)}"
      # Logger.debug("ll_p on node #{inspect(node)}: #{inspect(result)}")

      assert nil != :rpc.call(node, Process, :whereis, [:p_monitor]), "on node #{inspect(node)}"

      assert nil != :rpc.call(node, Process, :whereis, [:relay_gen]), "on node #{inspect(node)}"

      assert :rpc.call(node, TestSupport.ProcessMonitor, :check_system, []), "on node #{inspect(node)}"
    end)
  end

end
