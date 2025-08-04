defmodule Broadcasts.BEBTest do
  require Logger
  use ExUnit.Case, async: false
  alias Mix.Local
  alias ElixirSense.Log
  alias LinkLayer.LLGateway
  alias Broadcasts.BEB
  alias MinidoteTest.Support.BroadcastTestHelper


  # @moduletag :skip

  @nodes 5

  # @tag :skip
  setup_all do  
    BroadcastTestHelper.start_up(@nodes, "beb")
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
      "beb manager test msg text",
      :beb_delivered!
    )
  end

  # @tag :skip
  test "test beb-broadcast from a slave", %{nodes: nodes} do
    [slave | remaining_nodes] = nodes
    receiver_nodes = [node() | remaining_nodes]
    BroadcastTestHelper.run_broadcast(
      BEB,
      slave,
      receiver_nodes,
      :beb_deliver,
      "beb slave test msg text",
      :beb_delivered!
    )
  end

end
