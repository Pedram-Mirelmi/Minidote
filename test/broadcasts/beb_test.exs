defmodule Broadcasts.BEBTest do
  require Logger
  use ExUnit.Case, async: false
  alias Mix.Local
  alias ElixirSense.Log
  alias LinkLayer.LLGateway
  alias Broadcasts.BEB
  alias MinidoteTest.Support.BroadcastTestHelper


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
      :rpc.call(node, Minidote, :start, [true, true])
    end

    Minidote.start_link(true, true)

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

  # @tag :skip
  test "test beb-broadcast from manager", %{nodes: nodes} do
    BroadcastTestHelper.run_broadcast(
      BEB,
      node(),
      nodes,
      :beb_deliver,
      "This is the test msg",
      :beb_delivered!
    )
  end

  # @tag :skip
  test "test beb-broadcast from a slave", %{nodes: nodes} do
    {slave, nodes} = List.pop_at(nodes, 0)
    nodes = [node() | nodes]
    BroadcastTestHelper.run_broadcast(
      BEB,
      slave,
      nodes,
      :beb_deliver,
      "This is the test msg",
      :beb_delivered!
    )
  end

end
