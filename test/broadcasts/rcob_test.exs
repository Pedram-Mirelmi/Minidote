defmodule Broadcasts.RCOBTest do
  alias MinidoteTest.Support.BroadcastTestHelper
  alias Broadcasts.RCOB
  require Logger
  use ExUnit.Case, async: false

  # @moduletag :skip

  @nodes 5

  setup_all do
    BroadcastTestHelper.start_up(@nodes, "rcob")
  end


  test "test connectivity", %{nodes: nodes} do
    other_node = List.first(nodes)
    :rpc.call(other_node, Minidote.Test, :test2, [])
    {:ok, pid} = :rpc.call(other_node, DummyGen, :start, [])
    assert GenServer.call(pid, {:alive?}) == {:alive!}
  end

  # @tag :skip
  test "test rcob-broadcast from manager", %{nodes: nodes} do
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
    {slave, nodes} = List.pop_at(nodes, 0)
    nodes = [node() | nodes]
    BroadcastTestHelper.run_broadcast(
      RCOB,
      slave,
      nodes,
      :rcob_deliver,
      "rcob slave test msg text",

      :rcob_delivered!
    )
  end

end
