defmodule Broadcasts.RBTest do
  alias MinidoteTest.Support.BroadcastTestHelper
  alias Broadcasts.RB
  require Logger
  use ExUnit.Case, async: false

  # @moduletag :skip

  @nodes 5

  setup_all do
    BroadcastTestHelper.start_up(@nodes, "rb")
  end


  test "test connectivity", %{nodes: nodes} do
    other_node = List.first(nodes)
    :rpc.call(other_node, Minidote.Test, :test2, [])
    {:ok, pid} = :rpc.call(other_node, DummyGen, :start, [])
    assert GenServer.call(pid, {:alive?}) == {:alive!}
  end

  # @tag :skip
  test "test rb-broadcast from manager", %{nodes: nodes} do
    BroadcastTestHelper.run_broadcast(
      RB,
      node(),
      nodes,
      :rb_deliver,
      "rb manager test msg text",
      :rb_delivered!
    )
  end

  # @tag :skip
  test "test rb-broadcast from a slave", %{nodes: nodes} do
    {slave, new_nodes} = List.pop_at(nodes, 0)
    receiver_nodes = [node() | new_nodes]
    BroadcastTestHelper.run_broadcast(
      RB,
      slave,
      receiver_nodes,
      :rb_deliver,
      "rb slave test msg text",
      :rb_delivered!
    )
  end

end
