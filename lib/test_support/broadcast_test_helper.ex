defmodule MinidoteTest.Support.BroadcastTestHelper do
  alias TestSupport.ClusterUtility
  import ExUnit.Assertions
  import ExUnit.Callbacks
  require Logger

  @moduledoc """
Support module for testing broadcast layers (BEB, RB, RCOB) in isolation and in cluster settings.

  Provides helpers to:
  - do the setup_all and teardown phases of broadcast test modules for a local Minidote
     cluster on multiple nodes
  - Subscribe to broadcast topics across nodes
  - Send and verify broadcasted messages
  - Automatically clean up resources after each test

  Used primarily for validating message delivery, order, and duplication semantics.

  ## Functions
    - `start_up(n_nodes, algorithm)`
      - starts a test cluster with `n_nodes` and prepares it for the given broadcast algorithm.
        Registers an `on_exit` callback for cleanup.
    - `run_broadcast(module, broadcaster_node, receiver_nodes, topic, msg, tag)`
      – subscribes all nodes to a topic and verifies that every node (including the sender)
        receives the exact broadcasted message, tagged by `tag`.
"""


  def start_up(n_nodes, algorithm) do
    ClusterUtility.start_minidote_on_this_node()

    Logger.debug("testing #{inspect(algorithm)} started")
    Process.sleep(100)

    cluster = ClusterUtility.start_cluster(n_nodes, String.to_atom("#{algorithm}_test_cluster"))

    # Process.sleep(100)
    {:ok, nodes} = LocalCluster.nodes(cluster)
    # Logger.debug("starting minidote on nodes: #{inspect(nodes)}")
    ClusterUtility.start_minidote(cluster)

    on_exit(fn ->
      ClusterUtility.clean_up(cluster)
      ClusterUtility.stop_minidote_on_this_node()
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
    Process.sleep(1000)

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

end
