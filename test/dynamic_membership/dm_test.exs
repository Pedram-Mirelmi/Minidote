defmodule DynamicMembership.DmConnectivityTest do
  require LocalCluster
  alias Crdts.Counter_PN_OB
  alias TestSupport.Misc
  alias MinidoteTest.Support.BroadcastTestHelper
  alias TestSupport.ClusterUtility
  require Logger
  use ExUnit.Case, async: false
  @n_nodes 5

  setup_all do
    :ok = ClusterUtility.start_minidote_on_this_node()
    cluster = ClusterUtility.start_cluster(@n_nodes, :dm_test_base_cluster)
    :ok = ClusterUtility.start_minidote(cluster)
    on_exit(fn ->
      :ok = ClusterUtility.clean_up(cluster)
      :ok = ClusterUtility.stop_minidote_on_this_node()
    end)
    Process.sleep(500)
    {:ok, nodes} = LocalCluster.nodes(cluster)
    {:ok, nodes: nodes, cluster: cluster}
    # BroadcastTestHelper.start_up(@n_nodes, "ll")
  end


  # @tag :skip
  test "simple connectivity", %{nodes: nodes} do
    test_alive?(nodes)
  end

  # @tag :skip
  test "new nodes connect well", %{nodes: nodes} do
    # start a new cluster
    new_cluster = ClusterUtility.start_cluster(2, :new_nodes_cluster, "nn")
    {:ok, new_nodes} = LocalCluster.nodes(new_cluster)
    # all of the nodes will connect to manager => hence will be connected nodes in base cluster
    all_nodes = [node() | nodes ++ new_nodes]
    all_nodes_set = all_nodes |> MapSet.new()
    Enum.each(all_nodes, fn node ->
      other_nodes = all_nodes_set |> MapSet.delete(node)
      connected_nodes = :rpc.call(node, Node, :list, [])
      assert connected_nodes = other_nodes
    end)
    # now clean up this new cluster
    ClusterUtility.clean_up(new_cluster)
    # now everything should be cleaned up
    all_nodes_set = all_nodes_set |> MapSet.difference(new_nodes |> MapSet.new())
    Enum.each(all_nodes_set, fn node ->
      other_nodes = all_nodes_set |> MapSet.delete(node)
      connected_nodes = :rpc.call(node, Node, :list, [])
      assert connected_nodes = other_nodes
    end)
  end

  @tag timeout: :infinity
  test "Adding new node while being under stress / raft", %{nodes: base_nodes, cluster: base_cluster} do
    n_new_nodes = 10
    increment_times = 1000
    increment_by = 1
    new_cluster = ClusterUtility.start_cluster(n_new_nodes, :new_nodes_cluster, "nn")

    {:ok, new_nodes} = LocalCluster.nodes(new_cluster)

    counter_key = {"sc_k1", :counter_pn_ob, "b1"}
    Enum.each(base_nodes, fn node ->
      :ok = :rpc.call(node, Misc, :increment_counter, [counter_key, increment_times, 1, [respond_to: self()]])
    end)

    ClusterUtility.start_minidote(new_cluster)

    Enum.each(base_nodes, fn _ ->
      receive do
        {node, :done} ->
          # Logger.debug("node #{inspect(node)} finished updating")
          :ok
        _ ->
          Logger.warning("received unknown msg!")
      end
    end)

    Process.sleep(2200)

    base_nodes_eventual_values =
      Enum.reduce(base_nodes, %{}, fn node, acc_map ->
        {:ok, [value]} = :rpc.call(node, MinidoteApi, :read_objects, [[counter_key]])
        Map.put(acc_map, node, value)
      end)

    # Logger.debug("here are the results: #{inspect(base_nodes_eventual_values)}")

    assert base_nodes_eventual_values |> Map.values() |> MapSet.new() |> MapSet.size == 1

    base_nodes_eventual_value = base_nodes_eventual_values |> Map.values() |> Enum.at(0)

    new_nodes_eventual_values =
      Enum.reduce(new_nodes, %{}, fn new_node, acc_map ->
        {:ok, [value]} = :rpc.call(new_node, MinidoteApi, :read_objects, [[counter_key]])
        Map.put(acc_map, new_node, value)
      end)

    # Logger.debug("here are the results: #{inspect(new_nodes_eventual_values)}")

    assert new_nodes_eventual_values |> Map.values() |> MapSet.new() |> MapSet.size == 1

    new_nodes_eventual_value = new_nodes_eventual_values |> Map.values() |> Enum.at(0)

    expected_result = (length(base_nodes) * increment_times) * increment_by

    assert base_nodes_eventual_value == expected_result
    assert new_nodes_eventual_value == expected_result


    ClusterUtility.clean_up(new_cluster)

  end

   def test_alive?(nodes) do
    Enum.each(nodes, fn node ->
      assert nil != :rpc.call(node, Process, :whereis, [:ll_p]), "on node #{inspect(node)}"
      # Logger.debug("ll_p on node #{inspect(node)}: #{inspect(result)}")
      assert nil != :rpc.call(node, Process, :whereis, [:beb_p]), "on node #{inspect(node)}"


      assert nil != :rpc.call(node, Process, :whereis, [:p_monitor]), "on node #{inspect(node)}"

      assert nil != :rpc.call(node, Process, :whereis, [:relay_gen]), "on node #{inspect(node)}"

      assert :rpc.call(node, TestSupport.ProcessMonitor, :check_system, []), "on node #{inspect(node)}"
    end)
  end


  @tag timeout: :infinity
  test "Adding new node while being under stress / crdt", %{nodes: base_nodes, cluster: base_cluster} do
    n_new_nodes = 5
    increment_times = 5000
    increment_by = 1
    new_cluster = ClusterUtility.start_cluster(n_new_nodes, :new_nodes_cluster, "nn")

    {:ok, new_nodes} = LocalCluster.nodes(new_cluster)

    counter_key = {"k1", :counter_pn_ob, "b1"}
    Enum.each(base_nodes, fn node ->
      :ok = :rpc.call(node, Misc, :increment_counter, [counter_key, increment_times, 1, [respond_to: self()]])
    end)

    ClusterUtility.start_minidote(new_cluster)

    Enum.each(base_nodes, fn _ ->
      receive do
        {node, :done} ->
          # Logger.debug("node #{inspect(node)} finished updating")
          :ok
        _ ->
          Logger.warning("received unknown msg!")
      end
    end)

    # Process.sleep(2200)
    Logger.warning("This is NOT a warning, the test is going to take a while, please be patient!")

    base_nodes_eventual_values =
      Enum.reduce(base_nodes, %{}, fn node, acc_map ->
        {:ok, [value], _} = :rpc.call(node, MinidoteApi, :read_objects, [[counter_key]])
        Map.put(acc_map, node, value)
      end)

    # Logger.debug("here are the results: #{inspect(base_nodes_eventual_values)}")

    assert base_nodes_eventual_values |> Map.values() |> MapSet.new() |> MapSet.size == 1

    base_nodes_eventual_value = base_nodes_eventual_values |> Map.values() |> Enum.at(0)

    new_nodes_eventual_values =
      Enum.reduce(new_nodes, %{}, fn new_node, acc_map ->
        {:ok, [value], _} = :rpc.call(new_node, MinidoteApi, :read_objects, [[counter_key]])
        Map.put(acc_map, new_node, value)
      end)

    # Logger.debug("here are the results: #{inspect(new_nodes_eventual_values)}")

    assert new_nodes_eventual_values |> Map.values() |> MapSet.new() |> MapSet.size == 1

    new_nodes_eventual_value = new_nodes_eventual_values |> Map.values() |> Enum.at(0)

    expected_result = (length(base_nodes) * increment_times) * increment_by

    assert base_nodes_eventual_value == expected_result
    assert new_nodes_eventual_value == expected_result
    ClusterUtility.clean_up(new_cluster)
  end

  def test_alive?(nodes) do
  Enum.each(nodes, fn node ->
    assert nil != :rpc.call(node, Process, :whereis, [:ll_p]), "on node #{inspect(node)}"
    # Logger.debug("ll_p on node #{inspect(node)}: #{inspect(result)}")
    assert nil != :rpc.call(node, Process, :whereis, [:beb_p]), "on node #{inspect(node)}"


    assert nil != :rpc.call(node, Process, :whereis, [:p_monitor]), "on node #{inspect(node)}"

    assert nil != :rpc.call(node, Process, :whereis, [:relay_gen]), "on node #{inspect(node)}"

    assert :rpc.call(node, TestSupport.ProcessMonitor, :check_system, []), "on node #{inspect(node)}"
  end)
end


end
