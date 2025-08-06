import Config

config :minidote,
  # Primary configs

  manager_nodes: [
    :"manager@127.0.0.1",
    # :"manager@localhost",
    # :"manager@asus",
  ],

  # General architecture process names and configs
  ll_pg_group: :md_ll_group,
  ll_pname: :ll_p,
  beb_pname: :beb_p,
  rb_pname: :rb_p,
  rcob_pname: :rcob_p,
  crdt_pname: :crdt_p,

  # subscribe topics
  cluster_tplgy_t: :cluster_topology_topic,

  ll_deliver_t: :ll_deliver,
  beb_deliver_t: :beb_deliver,
  rb_deliver_t: :rb_deliver,
  rcob_deliver_t: :rcob_deliver,

  # Raft configuration

  md_raft_cluster_name: :md_raft_cluster




config :logger, :console,
  level: :debug,
  # backends: [:console],
  format: "[$level] $metadata $message\n",
  metadata: [:node, :module, :function, :line]
