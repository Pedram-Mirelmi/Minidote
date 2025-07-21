defmodule Minidote.Types do
  alias Crdts.CRDT
  alias Utility.VectorClock
  # alias CRDTs.Set_AW_OP


  @type clock :: %VectorClock{}


  @type key_bin :: binary()
  @type bucket_bin :: binary()
  @type key :: {key_bin(), CRDT.crdt_type(), bucket_bin()}

  @type external_update :: {key(), CRDT.operation(), CRDT.args()}
  @type external_effect :: {key(), CRDT.internal_effect()}



  @type md_node() :: term()

  @type task :: {:read_objects, list(key())} | {:update_objects, list(external_update())}

  @type pending_task :: {md_node(), clock(), list(task())}



end
