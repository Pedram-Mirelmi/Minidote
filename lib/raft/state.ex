defmodule Raft.State do
  require Logger
  alias Minidote.Types
  alias CrdtServer.Db
  alias Raft.State
  defstruct db: %Db{}

  @moduledoc """
  The `Raft.State` module defines the internal state structure for the **Raft-Machine**
  in strong consistency path in Minidote.

  It contains a `Db` instance (reused from the CRDT path) and supports
  the same operations — `read_objects/2` and `update_objects/2` — but now executed
  under Raft consensus, applying the generated effect right away without propagating
  them to other nodes.

  ### Responsibilities:
  - Stores the current CRDT database as a `Db` struct
  - Applies updates via `Db.batch_update/4` with options:
    `acc_crdts: %{}, acc_effects: :queue.new(), update_db?: true` to update the db in place
  - Provides read access to CRDT values using `Db.read_objects/2`

  ### Integration:
  - Used as the internal state for `Raft.Machine`
  - Ensures that Raft state transitions are deterministic and side-effect-free

  ### Characteristics:
  - No vector clocks are used (Raft ensures linearizability)
  - All writes go through Raft consensus, avoiding divergence

  See also: `Raft.Machine`, `Raft.Util`, `CrdtServer.Db`
  """

  @type t() :: %State{db: Db.t()}

  @spec new(Db.t()) :: t()
  def new(data \\ %Db{}) do
    %State{db: data}
  end

  @spec read_objects(t(), list(Types.key())) :: {:ok, map()} | {:error, any()}
  def read_objects(%State{db: db}, keys) do
    Db.read_objects(db, keys)
  end

  @spec update_objects(t(), list(Types.external_update())) :: {:ok, t()}
  def update_objects(%State{db: db} = state, updates) do
    {:ok, new_db, _updated_crdts, _effects} = Db.batch_update(db, updates, acc_crdts: %{}, acc_effects: :queue.new(), update_db?: true)
    {:ok, %State{state | db: new_db}}
  end

end
