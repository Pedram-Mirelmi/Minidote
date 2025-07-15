defmodule LinkLayer.LLGatewayTest do
  require Logger
  use ExUnit.Case, async: false
  alias MinidoteTest.Support.BroadcastTestHelper
  alias ElixirSense.Log
  alias LinkLayer.LLGateway

  @moduletag :skip
  @nodes 4

  # @tag :skip
  setup_all do
    BroadcastTestHelper.start_up(@nodes, "ll")
  end

  # @tag :skip
  test "test connectivity", %{nodes: nodes} do
    other_node = List.first(nodes)
    :rpc.call(other_node, Minidote.Test, :test2, [])
    {:ok, pid} = :rpc.call(other_node, DummyGen, :start, [])
    assert GenServer.call(pid, {:alive?}) == {:alive!}
  end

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
      "This is the test msg",
      :ll_delivered!
    )
  end

  test "test pg monitor", %{nodes: nodes} do
    group_name = Application.get_env(:minidote, :ll_group)
    parent = self()
    fun = fn msg ->
      send(parent, msg)
    end
    subscription = {:fn, fun}
    LLGateway.subscribe(subscription, :cluster_topology_topic)
    :pg.join(group_name, self())
    receive do
      {:join, group, [pid]} ->
        assert group == group_name
        assert pid == self()
    end
    :pg.leave(group_name, self())
    receive do
      {:leave, group, [pid]} ->
        assert group == group_name
        assert pid == self()
    end


  end


end
