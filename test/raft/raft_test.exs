defmodule Raft.RaftTest do
  use ExUnit.Case, async: false
  require Logger
  alias TestSupport.ClusterUtility
  alias Crdts.Counter_PN_OB
  alias TestSupport.ClusterUtility
  require Crdts.CRDT

  @n_nodes 2

  defp key(i), do: {<<"sc_k#{i}">>, :counter_pn_ob, <<"b#{i}">>}

  setup_all do
    Logger.debug("Testing cluster crdt server started")
    cluster = ClusterUtility.start_cluster(@n_nodes, :multinode_test_cluster)
    :ok = ClusterUtility.start_minidote_on_this_node()
    ClusterUtility.start_minidote(cluster)
    {:ok, nodes} = LocalCluster.nodes(cluster)

    on_exit(fn ->
      ClusterUtility.stop_minidote(cluster)
      :ok = ClusterUtility.stop_minidote_on_this_node()
      Logger.debug("Testing cluster crdt server finished")
    end)
    Process.sleep(500) # Wait for the cluster, nodes, process and pg-groups to stabilize
    {:ok, nodes: nodes}
  end

  describe "Connectivity tests" do


    test "test node connectivity", %{nodes: nodes} do
      # assert length(Node.list()) == @n_nodes
      all_nodes_set = MapSet.new(nodes) |> MapSet.put(node())
      Enum.each(nodes, fn node ->
        remote_node_connected_nodes = :rpc.call(node, Node, :list, [])
        assert length(remote_node_connected_nodes) == @n_nodes
        remote_node_all_nodes_set = MapSet.new(remote_node_connected_nodes) |> MapSet.put(node)
        assert remote_node_all_nodes_set == all_nodes_set
      end)
    end

    test "test pg group connectivity", %{nodes: nodes} do
      Process.sleep(500)
      group_name = Application.get_env(:minidote, :ll_pg_group)
      members = :pg.get_members(:global, group_name)
      assert length(members) == @n_nodes + 1 # +1 for the current node
      Enum.each(nodes, fn node ->
        remote_node_pg_members = :rpc.call(node, :pg, :get_members, [:global, group_name])
        assert length(remote_node_pg_members) == @n_nodes + 1 # +1 for the current node
        assert MapSet.new(remote_node_pg_members) == MapSet.new(members)
      end)
    end
  end

  test "debugging", %{nodes: nodes} do
    Process.sleep(2000)
    key = key(1)
    other_node = List.first(nodes)
    updates = [{key, :increment, []}]
    :rpc.call(other_node, MinidoteApi, :update_objects, [updates])
    local_value = MinidoteApi.read_objects([key])
    Logger.debug("Local value: #{inspect(local_value)}")
    Logger.debug("members: #{inspect(:ra.members(Raft.Util.self_server_id()))}")
  end

  @tag :skip
  describe "single operation tests" do
    test "one operation from one node and check on other nodes", %{nodes: nodes} do
      all_nodes_list = [node() | nodes]
      all_nodes_set = MapSet.new(all_nodes_list)
      Enum.each(all_nodes_list, fn node ->
        remaining_nodes = all_nodes_set |> MapSet.delete(node)
        updates = [{key(node), :increment, []}]
        # Logger.debug("updating #{inspect(updates)} on node #{inspect(node)}")
        :rpc.call(node, MinidoteApi, :update_objects, [updates, :ignore])
      end)
      Process.sleep(500)
      Enum.each(all_nodes_list, fn node ->
        assert {:ok, [1]} = :rpc.call(node, MinidoteApi, :read_objects, [[key(node)]]), "On the node #{inspect(node)} itself"
        remaining_nodes = all_nodes_set |> MapSet.delete(node)
        Enum.each(remaining_nodes, fn other_node ->
          assert {:ok, [1]} = :rpc.call(other_node, MinidoteApi, :read_objects, [[key(node)]]), "on the node #{inspect(other_node)}"
        end)
      end)
    end
  end



  @tag :skip
  describe "concurrent tests" do
    test "single crdt, multiple nodes", %{nodes: nodes} do
      increment_times = 20
      key = key(1)
      all_nodes = [node() | nodes]
      Enum.each(all_nodes, fn node ->
        updates = [{key, :increment, []}]
        for i <- 1..increment_times do
          spawn(fn ->
            :rpc.call(node, MinidoteApi, :update_objects, [updates, :ignore])
          end)
        end
      end)
      final_result = (@n_nodes + 1) * 20

      Enum.each(all_nodes, fn node ->
        assert {:ok, [^final_result]} = :rpc.call(node, MinidoteApi, :read_objects, [[key]])
      end)
    end
  end




end
