import Config

config :minidote,
  ll_pg_group: :md_ll_group,
  ll_pname: :ll_p,
  crdt_pname: :crdt_p,
  api_pname: :api_p,

  beb_pname: :beb_p,
  rb_pname: :rb_p,
  rcob_pname: :rcob_p

config :logger,
  level: :debug

config :logger, :console,
  format: "[$level] $metadata $message\n",
  metadata: [:node, :module, :function, :line]
