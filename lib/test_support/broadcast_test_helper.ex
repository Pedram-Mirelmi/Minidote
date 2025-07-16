defmodule MinidoteTest.Support.BroadcastTestHelper do
  alias MinidoteTest.Support.BroadcastTestHelper
  import ExUnit.Assertions
  import ExUnit.Callbacks
  require Logger

  def start_up(n_nodes, algorithm) do
    Logger.debug("testing #{inspect(algorithm)} started")
    Process.sleep(100)
    {:ok, cluster} = LocalCluster.start_link(n_nodes, [
      applications: [
        :logger,
        :runtime_tools,
        :minidote
      ],


      files: [
        __ENV__.file
      ],

      name: String.to_atom(":#{algorithm}_test_cluster"),
      prefix: "test_node"
    ])

    # Process.sleep(100)
    {:ok, nodes} = LocalCluster.nodes(cluster)
    # Logger.debug("starting minidote on nodes: #{inspect(nodes)}")
    for node <- nodes do
      :rpc.call(node, BroadcastTestHelper, :start_minidote, [algorithm])
    end

    start_minidote(algorithm)

    on_exit(fn ->
      Enum.each(nodes, fn node ->
        :rpc.call(node, BroadcastTestHelper, :stop_minidote, [algorithm])
        LocalCluster.stop(cluster, node)
      end)
      # Process.sleep(300)

      LocalCluster.stop(cluster)
      stop_minidote(algorithm)
      Logger.debug("testing #{inspect(algorithm)} finished")
      Process.sleep(500)
    end)
    Process.sleep(500)

    Logger.info("finished setup")

    {:ok, nodes: nodes}
  end

  def run_broadcast(broadcast_module, broadcaster_node, receiver_nodes, broadcast_topic, broadcast_msg, test_response_header) do
    # broadcast_msg = "This is the test msg"
    # Process.sleep(100)

    parent = self()
    # what to do after delivering?
    fun = fn {from, msg} -> # `from` is pid of the ll of the corresponsing node
      send(parent, {test_response_header, node(), node(from), msg})
    end
    subscription = {:fn, fun}

    nodes_set = MapSet.new(receiver_nodes) |> MapSet.put(broadcaster_node)
    # subscribing for the remote nodes
    Enum.each(nodes_set, fn node ->
      :rpc.call(node, broadcast_module, :subscribe, [subscription, broadcast_topic])
    end)
    # Process.sleep(100)

    # broadcast from broadcaster node
    :rpc.call(broadcaster_node, broadcast_module, :broadcast, [broadcast_msg])

    # now every remote node including the broadcaster node will deliver the broadcasted msg
    # and should send it to this process
    # Process.sleep(100)

    Enum.reduce(nodes_set, MapSet.new(), fn _, received_set ->
      receive do
        {header, node, msg_original_sender, msg} ->
          assert header == test_response_header
          assert msg == broadcast_msg
          assert msg_original_sender == broadcaster_node
          # Logger.notice("received back from node #{inspect(node)} msg '#{(inspect(msg))}' from #{inspect(msg_original_sender)}")
          assert MapSet.member?(nodes_set, node)
          assert not MapSet.member?(received_set, node)
          MapSet.put(received_set, node)
      after
        5000 ->
          flunk("Did not receive a message from all nodes in time!")
      end
    end)

    # Process.sleep(100)
    {:message_queue_len, len} = Process.info(self(), :message_queue_len)
    assert len == 0
  end

  def start_minidote(broadcast_alg) do
    case broadcast_alg do
      "ll" ->
        Minidote.start(true)
      "beb" ->
        Minidote.start(true, true)
      "rb" ->
        Minidote.start(true, true, true)
      "rcob" ->
        Minidote.start(true, true, true, true)
    end
  end

  def stop_minidote(broadcast_alg) do
    case broadcast_alg do
      "ll" -> Minidote.stop(true)
      "beb" -> Minidote.stop(true, true)
      "rb" -> Minidote.stop(true, true, true)
      "rcob" -> Minidote.stop(true, true, true, true)
    end
  end

end
