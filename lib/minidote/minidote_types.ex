defmodule Minidote.Types do
  alias Crdts.CRDT
  alias Utility.VectorClock
  # alias CRDTs.Set_AW_OP


  @type clock :: %VectorClock{} | :ignore | :nilclock

  @type key_space :: :ec | :sc

  @type key_bin :: binary()
  @type bucket_bin :: binary()

  @type api_key :: {key_bin(), CRDT.crdt_atom_type(), bucket_bin()}
  @type key :: {key_bin(), CRDT.crdt_type(), bucket_bin()}

  # @type key_space :: :sc | :ec
  @type api_update :: {api_key(), CRDT.operation(), CRDT.args()}
  @type external_update :: {key(), CRDT.operation(), CRDT.args()}
  @type external_effect :: {key(), CRDT.internal_effect()}

  @type crdt_map :: %{key() => CRDT.crdt()}
  @type effects_queue :: :queue.queue(external_effect())

  @type md_node :: atom()
  @type md_node_id :: {node(), binary()}
  @type unique_id() :: {md_node_id(), integer()}
  @type md_client :: pid()

  @type task :: {:read_objects, list(key())} | {:update_objects, list(external_update())}

  @type pending_task :: {md_node(), clock(), list(task())}

  @type delayed_response :: {md_node(), term()}

  @type reason :: term()


end
