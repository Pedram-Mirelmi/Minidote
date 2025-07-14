defmodule Broadcasts.BEBTest do
  require Logger
  use ExUnit.Case, async: false
  alias Mix.Local
  alias ElixirSense.Log
  alias LinkLayer.LLGateway
  alias Broadcasts.BEB

  @nodes 5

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
    broadcast_msg = "This is the test msg"
    parent = self()
    # what to do after delivering?
    fun = fn from, msg -> # `from` is pid of the ll of the corresponsing node
      send(parent, {:beb_delivered!, node(from), msg})
    end
    subscription = {:fn, fun}

    # subscribing for the remote nodes
    Enum.each(nodes, fn node ->
      :rpc.call(node, BEB, :subscribe, [subscription])
    end)
    # subscribing for the local node
    BEB.subscribe(subscription)

    # broadcast from local node

    BEB.broadcast(broadcast_msg)

    # add the local node to the set of all nodes
    nodes_set = MapSet.new(nodes) |> MapSet.put(node())

    # now every remote node including the local node will deliver the broadcasted msg
    # and should send it to this process
    for _ <- 1..MapSet.size(nodes_set) do
      receive do
        {:beb_delivered!, from, msg} ->
          Logger.notice("received msg '#{inspect(msg)}' from #{inspect(from)}")
          assert MapSet.member?(nodes_set, from)
          assert msg == broadcast_msg
          nodes_set = nodes_set |> MapSet.delete(from)
      end
    end
    Process.sleep(100)
    {:message_queue_len, len} = Process.info(self(), :message_queue_len)
    assert len == 0
  end

  # @tag :skip
  test "test beb-broadcast from a slave", %{nodes: nodes} do
    broadcast_msg = "This is the test msg"
    parent = self()
    # what to do after delivering?
    fun = fn from, msg -> # `from` is pid of the ll of the corresponsing node
      send(parent, {:beb_delivered!, node(from), msg})
    end
    subscription = {:fn, fun}

    # subscribing for the remote nodes
    Enum.each(nodes, fn node ->
      :rpc.call(node, BEB, :subscribe, [subscription])
    end)
    # subscribing to receive the result of the broadcast
    BEB.subscribe(subscription)

    # broadcast from a slave
    slave = List.first(nodes)
    :rpc.call(slave, BEB, :broadcast, [broadcast_msg])

    # add the local node to the set of all nodes
    nodes_set = MapSet.new(nodes) |> MapSet.put(node())

    # now every remote node including the local node will deliver the broadcasted msg
    # and should send it to this process
    for _ <- 1..MapSet.size(nodes_set) do
      receive do
        {:beb_delivered!, from, msg} ->
          Logger.notice("received msg '#{msg}' from #{inspect(from)}")
          assert MapSet.member?(nodes_set, from)
          assert msg == broadcast_msg
          nodes_set = nodes_set |> MapSet.delete(from)
      end
    end
    Process.sleep(100)
    {:message_queue_len, len} = Process.info(self(), :message_queue_len)
    assert len == 0
  end

end
