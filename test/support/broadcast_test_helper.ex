# defmodule MinidoteTest.Support.BroadcastTestHelper do
#   import ExUnit.Assertions
#   require Logger



#   def run_broadcast(broadcast_module, receiver_nodes, broadcaster_node, broadcast_topic, broadcast_msg, test_response_header) do
#     # broadcast_msg = "This is the test msg"
#     parent = self()
#     # what to do after delivering?
#     fun = fn {from, msg} -> # `from` is pid of the ll of the corresponsing node
#     send(parent, {test_response_header, node(from), msg})
#   end
#   subscription = {:fn, fun}

#   nodes_set = MapSet.new(receiver_nodes) |> MapSet.put(broadcaster_node)
#   # subscribing for the remote nodes
#   Enum.each(nodes_set, fn node ->
#     :rpc.call(node, broadcast_module, :subscribe, [subscription, broadcast_topic])
#   end)
#   # broadcast from local node
#   broadcast_module.broadcast(broadcast_msg)

#   # now every remote node including the local node will deliver the broadcasted msg
#   # and should send it to this process
#   for _ <- 1..MapSet.size(nodes_set) do
#     Logger.debug("in the test helper!!!")
#     receive do
#       {header, from, msg} ->
#         assert header == test_response_header
#         Logger.notice("received msg '#{(inspect(msg))}' from #{inspect(from)}")
#         assert MapSet.member?(nodes_set, from)
#         assert msg == broadcast_msg
#         nodes_set = nodes_set |> MapSet.delete(from)
#     end
#   end
#     Process.sleep(100)
#     {:message_queue_len, len} = Process.info(self(), :message_queue_len)
#     assert len == 0
#   end

# end
