defmodule MinidoteTest.Support.BroadcastTestHelper do
  import ExUnit.Assertions
  require Logger



  def run_broadcast(broadcast_module, broadcaster_node, receiver_nodes, broadcast_topic, broadcast_msg, test_response_header) do
    # broadcast_msg = "This is the test msg"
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
    # broadcast from broadcaster node
    :rpc.call(broadcaster_node, broadcast_module, :broadcast, [broadcast_msg])

    # now every remote node including the broadcaster node will deliver the broadcasted msg
    # and should send it to this process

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
      end
    end)

    Process.sleep(100)
    {:message_queue_len, len} = Process.info(self(), :message_queue_len)
    assert len == 0
  end


end
