import Config

config :minidote,
  ll_pg_group: :md_ll_group,
  ll_pname: :ll_p,
  crdt_pname: :crdt_p,
  api_pname: :api_p,

  beb_pname: :beb_p,
  rb_pname: :rb_p,
  rcob_pname: :rcob_p,

  # n_nodes: 5
  # subscribe topics
  cluster_tplgy_t: :cluster_topology_topic,

  ll_deliver_t: :ll_deliver,
  beb_deliver_t: :beb_deliver,
  rb_deliver_t: :rb_deliver,
  rcob_deliver_t: :rcob_deliver,
  crdt_msgs_t: :crdt_msgs






config :logger, :console,
  level: :debug,
  # backends: [:console],
  format: "[$level] $metadata $message\n",
  metadata: [:node, :module, :function, :line]
