defmodule Raft.Machine do
  require Logger
  alias Minidote.Types
  alias Raft.State
  @behaviour :ra_machine

  @moduledoc """
  The `Raft.Machine` module defines the **replicated state machine (RSM)** for the
  strongly consistent key-value store in Minidote, used by the `:ra` library.

  It implements the `:ra_machine` behavior and processes `update_objects` and `read_objects` commands,
  storing CRDTs internally reusing the same CRDT-compatible `Db` module.

  As mentioned in the README.md file:

  - "The SC space allows for the same operations on the same CRDTs, with the difference that
    no CRDT effect is propagated to the cluster and is applied right away because well... we have strong consistency!"

  - "Additionally, we can only use the multi-value register CRDT to have a strongly consistent
    key-value store. However, other operations on other CRDTs such as incrementing a counter or
    adding to a set or updating a nested CRDT in map CRDT could provide more flexibility in some
    cases."


  ### Responsibilities:
  - Implements the Raft state machine callback via `apply/3`
  - Supports consistent and local `read_objects/1` through `Raft.Util.do_read_operation/2`
  - Delegates all logic to `Raft.State`, keeping this module simple.

  ### Commands:
  - `{:update_objects, updates}` → Applies and commits updates to the DB
  - Reads are handled via anonymous functions passed to Raft.Util

  ### Characteristics:
  - Stateless interface; the actual state is handled by `Raft.State`
  - Compatible with Minidote's CRDT structure and API

  See also: `Raft.State`, `Raft.Util`, `:ra`, `CrdtServer.Db`
  """


  def init(_conf) do
    # Logger.debug("Raft machine initialized on node: #{inspect(node())} with state: #{inspect(init_state)}")
    # {:ok, init_state, []}
    %State{}
  end

  def apply(_meta, {:update_objects, updates}, state) do
    {:ok, new_state} = State.update_objects(state, updates)
    {new_state, :ok, []}
  end

  def read_objects(keys) do
    read_fun = fn state ->
      State.read_objects(state, keys)
    end
    case Raft.Util.do_read_operation(read_fun) do
      {:ok, reply} ->
        {:ok, reply}
      {:error, reason} ->
        {:error, reason}
      {:timeout, _server_id} ->
        {:error, :timeout}
      end
    Raft.Util.do_read_operation(read_fun)
  end

  @spec update_objects(list(Types.external_update())) :: {:error, any()} | {:ok, any()} | :timeout
  def update_objects(updates) do
    command = {:update_objects, updates}
    Raft.Util.send_over_cluster(command)
  end



end
