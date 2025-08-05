defmodule TestSupport.ClusterUtility do
  alias TestSupport.ClusterUtility
  require Logger
  def start_cluster(n_nodes, name, prefix \\ "n") do
    {:ok, cluster} = LocalCluster.start_link(n_nodes, [
      applications: [
        :logger,
        :runtime_tools,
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

  def start_minidote(cluster) do
    {:ok, nodes} = LocalCluster.nodes(cluster)
    for node <- nodes do
      :ok = :rpc.call(node, ClusterUtility, :start_minidote_on_this_node, [])
    end
    :ok
  end

  def stop_minidote(cluster) do
    {:ok, nodes} = LocalCluster.nodes(cluster)
    for node <- nodes do
      :ok = :rpc.call(node, ClusterUtility, :stop_minidote_on_this_node, [])
    end
  end

  def start_minidote_on_this_node() do
    # if node() == :"nonode@nohost" do
    #   Logger.warning("Starting Minidote on a non-node host, setting node name to manager@localhost")
    #   Node.start(:manager@localhost)
    # end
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
