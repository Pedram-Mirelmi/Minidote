defmodule TestSupport.ClusterUtility do
  require Logger
  def start_cluster(n_nodes, name, prefix \\ "n") do
     {:ok, cluster} = LocalCluster.start_link(n_nodes, [
      applications: [
        :logger,
        :runtime_tools,
        :minidote
      ],

      files: [
        __ENV__.file
      ],

      name: name,
      prefix: prefix
    ])
    cluster
  end

  def start_minidote(cluster, opts) do
    {:ok, nodes} = LocalCluster.nodes(cluster)
    # Logger.debug("starting minidote on nodes: #{inspect(nodes)}")
    for node <- nodes do
      :ok = :rpc.call(node, Minidote, :start, [opts])
    end
  end

  def stop_minidote(cluster) do
    {:ok, nodes} = LocalCluster.nodes(cluster)
    for node <- nodes do
      :ok = :rpc.call(node, Minidote, :stop, [])
    end
  end

end
