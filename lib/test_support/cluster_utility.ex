defmodule TestSupport.ClusterUtility do
  alias TestSupport.ClusterUtility
  require Logger

  @moduledoc """
  Utility functions for spawning and managing local Minidote clusters using the `LocalCluster` testing library.

  This module enables you to spin up multiple named nodes in parallel, simulate real-world cluster dynamics,
  and automate start/stop behavior for the Minidote app within those nodes.

  ## Functions
  
    - `start_cluster(n_nodes, name, prefix \\ "n")`
      – starts a `LocalCluster` with `n_nodes`, under the given name and optional node prefix.
    - `start_minidote(cluster)`
      – starts Minidote on all nodes in the cluster.
    - `stop_minidote(cluster)`
      – stops Minidote on all nodes in the cluster.
    - `clean_up(cluster)`
      – full teardown: stops Minidote, stops nodes, and tears down the cluster.
    - `start_minidote_on_this_node()`
      – ensures Minidote is running on the current node.
    - `stop_minidote_on_this_node()`
      – stops Minidote if running on the current node, with logging for failed or duplicate stops.
"""



  def start_cluster(n_nodes, name, prefix \\ "n") do
    {:ok, cluster} = LocalCluster.start_link(n_nodes, [
      applications: [
        :logger,
        :runtime_tools,
        :global,
        # :minidote
      ],

      files: [
        __ENV__.file
      ],

      name: name,
      prefix: prefix
    ])
    cluster
  end

  def clean_up(cluster) do
    stop_minidote(cluster)
    {:ok, nodes} = LocalCluster.nodes(cluster)
    Enum.each(nodes, fn node ->
      :ok = LocalCluster.stop(cluster, node)
    end)
    :ok = LocalCluster.stop(cluster)
  end

  def start_minidote(cluster) do
    {:ok, nodes} = LocalCluster.nodes(cluster)
    for node <- nodes do
      :ok = :rpc.call(node, ClusterUtility, :start_minidote_on_this_node, [])
      # :ok = :rpc.call(node, :logger, :set_application_level, [:global, :error])
    end
    :ok
  end

  def stop_minidote(cluster) do
    {:ok, nodes} = LocalCluster.nodes(cluster)
    for node <- nodes do
      :ok = :rpc.call(node, ClusterUtility, :stop_minidote_on_this_node, [])
    end
    :ok
  end

  def start_minidote_on_this_node() do
    case Application.ensure_all_started(:minidote) do
      {:ok, _} ->
        :ok
      {:error, {:already_started, _}} ->
        :ok
      {:error, reason} ->
        Logger.error("Failed to start Minidote on this node: #{inspect(reason)}")
        {:error, reason}
    end
  end

  def stop_minidote_on_this_node() do
    case Application.stop(:minidote) do
      :ok ->
        :ok
      {:error, {:not_started, _}} ->
        Logger.warning("Minidote was not started on this node")
        :ok
      {:error, reason} ->
        Logger.error("Failed to stop Minidote on this node: #{inspect(reason)}")
        {:error, reason}
    end
  end

end
