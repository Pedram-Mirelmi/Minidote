defmodule LinkLayer.LLGatewayTest do
  require Logger
  use ExUnit.Case, async: false
  alias MinidoteTest.Support.BroadcastTestHelper
  alias Mix.Local
  alias ElixirSense.Log
  alias LinkLayer.LLGateway
  alias Broadcasts.BEB

  # @moduletag :skip
  @nodes 1

  # @tag :skip
  setup_all do
    {:ok, cluster} = LocalCluster.start_link(@nodes, [
      applications: [
        :logger,
        :runtime_tools,
        :minidote
      ],

      files: [
        __ENV__.file
      ],

      name: :beb_test_cluster,
      prefix: "test_node"
    ])

    {:ok, nodes} = LocalCluster.nodes(cluster)
    for node <- nodes do
      :rpc.call(node, Minidote, :start, [true])
    end

    Minidote.start_link(true)

    on_exit(fn ->
      Enum.each(nodes, fn node ->
        LocalCluster.stop(cluster, node)
      end)
      LocalCluster.stop(cluster)
      Minidote.stop()

    end)

    Logger.info("finished setup")

    {:ok, nodes: nodes}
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
