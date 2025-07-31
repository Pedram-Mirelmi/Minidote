defmodule TestSupport.ClusterHelper do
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


end
