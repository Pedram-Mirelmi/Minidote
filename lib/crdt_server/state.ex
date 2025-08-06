defmodule CrdtServer.State do
  require Crdts.CRDT
  require Logger
  alias Crdts.CRDT
  alias Minidote.Types
  alias Utility.VectorClock
  alias CrdtServer.Db
  alias CrdtServer.State

  @moduledoc """
  The `CrdtServer.State` module defines and manages the internal state structure used
  by `CrdtServer`. It encapsulates the vector clock, in-memory database, and pending
  requests to enforce causal and session guarantees.

  This module provides helper functions for:
  - Applying downstream CRDT effects from remote nodes
  - Processing client reads and updates while respecting vector clock causality
  - Managing and checking pending requests
  - Updating the vector clock when local or remote operations are applied

  ### Responsibilities:
  - **Vector Clock (`vc`)**: Tracks causal history of all received updates from remote nodes.
  - **Database (`db`)**: Stores CRDT objects using the `CrdtServer.Db` module.
  - **Pending Requests**: Queues client requests that arrive with a future clock.

  ### Request Handling:
  - If a request’s clock is ahead of the server clock, it is stored as a pending request.
  - Upon processing incoming effects from other nodes, the state checks whether any
    pending requests can now be executed. If yes, extracts the ready ones and processes them.
  - Updates are applied in batches, and their effects are queued for broadcast.
  - If a remote effect triggers a series of pending requests, they are processed in one go,
      and the generated effects are propagated as 1 batch effect message to reduce network traffic.
      However, reads and writes orders within each request are kept intact. But individual
      requests are not in partial causal order (all concurrent), so they can be processed in any order.

  ### Key Functions:
  - `apply_downstream_effect/3`: Applies remote CRDT effects and triggers ready pending requests.
  - `read_objects/4`: Reads current values for a set of keys, if causally ready; otherwise queues them.
  - `update_objects/4`: Applies updates if causally ready; otherwise queues them.
  - `increment_clock/2`: Advances the server’s vector clock for local or remote nodes.

  This module is tightly coupled with `CrdtServer.Db` and is not meant to be called directly
  outside the CRDT server lifecycle.

  See also: `CrdtServer`, `CrdtServer.Db`, `Utility.VectorClock`
  """


  defstruct vc: VectorClock.new(), db: Db.new(), pending_reqs: [], pending_responses: %{%VectorClock{} => []}

  @type t() :: %State{
          vc: VectorClock.t(),
          db: Db.t(),
          pending_reqs: list(pending_req())
        }

  @type transferable_state :: %{
          vc: VectorClock.t(),
          db: Db.t(),
          pending_reqs: []
  }

  @type req :: {:read_objects, list(Types.key())}
    | {:update_objects, list(Types.external_update())}


  @type pending_req :: {Types.md_client(), VectorClock.t(), req()}

  @spec new() :: %CrdtServer.State{
          db: %CrdtServer.Db{data: %{}},
          pending_reqs: [],
          vc: %Utility.VectorClock{v: %{}}
        }
  def new() do
    %State{}
  end


  @spec apply_downstream_effect(
          t(),
          list(Types.external_effect())
        ) :: {:ok, t(), list(Types.delayed_response()), list(Types.external_effect())}
  def apply_downstream_effect(%State{db: db, pending_reqs: pending_reqs, pending_responses: pending_responses, vc: server_vc} = state, effects) do
    {:ok, updated_crdts} = Db.batch_apply(db, effects, acc_crdts: %{}, update_db?: false)
    {new_pending_reqs, ready_reqs} = extract_ready_reqs(pending_reqs, server_vc)
    {updates, reads} = split_updates_and_reads(ready_reqs)
    {new_updated_crdts, new_effects, responses} =
      Enum.reduce(
        updates,
        {updated_crdts, :queue.new(), :queue.new()},
        fn {from_client, _req_vc, {:update_objects, updates}}, {acc_updated_crdts, acc_effects, acc_responses} ->
          {:ok, new_updated_crdts, new_acc_effects} = Db.batch_update(db, updates, acc_crdts: acc_updated_crdts, acc_effects: acc_effects, update_db?: false)
          new_acc_responses = :queue.in({from_client, {:ok, server_vc}}, acc_responses) # later we'll respond `from` with: `:ok`
          {new_updated_crdts, new_acc_effects, new_acc_responses}
        end
      )

    new_db = Db.direct_update(db, new_updated_crdts)

    {ready_responses, remaining_pendings_responses} =
      extract_ready_responses(pending_responses, server_vc)

    ready_responses = Enum.map(ready_responses, fn {from_client, response} ->
      {from_client, {response, server_vc}}
    end)

    responses = Enum.reduce(ready_responses, responses, fn {from_client, response}, acc_responses ->
      :queue.in({from_client, response}, acc_responses)
    end)

    responses =
      Enum.reduce(
        reads,
        responses,
        fn {from_client, _req_vc, {:read_objects, keys}}, acc_responses ->
          objects = Db.read_objects(new_db, keys)
          new_acc_responses = :queue.in({from_client, objects}, acc_responses) # later we'll respond `from` with read objects
          new_acc_responses
        end
      )
    new_state = %State{state | db: new_db, pending_reqs: new_pending_reqs, pending_responses: remaining_pendings_responses}

    {:ok, new_state, :queue.to_list(responses), :queue.to_list(new_effects)}
  end

  @spec read_objects(t(), list(Types.key()), Types.md_client(), Types.clock()) ::
          {:ok, list(CRDT.value())}
          | {:pending, t()}
  def read_objects(
    %State{
      vc: server_vc,
      db: db,
    } = state,
    keys,
    from_client,
    req_vc
  ) do
    if req_vc == :ignore or VectorClock.leq(req_vc, server_vc) do
      objects = Db.read_objects(db, keys)
      {:ok, objects}
    else
      new_state = add_pending_request(state, from_client, req_vc, {:read_objects, keys})
      {:pending, new_state}
    end
  end

  @spec update_objects(t(), list(Types.external_update()), Types.md_client(), Types.clock()) ::
          {:pending, t()}
          | {:pending, t(), list(Types.external_effect())}
  def update_objects(
    %State{
      vc: server_vc,
      db: db,
    } = state,
    updates,
    from_client,
    req_vc
  ) do
    if req_vc == :ignore or VectorClock.leq(req_vc, server_vc) do
      {:ok, _updated_crdts, downstream_effects} = Db.batch_update(db, updates, acc_crdts: %{}, acc_effects: :queue.new(), update_db?: false)
      new_state = add_pending_response(state, server_vc, from_client, :ok)
      {:pending, new_state, :queue.to_list(downstream_effects)}
    else
      new_state = add_pending_request(state, from_client, req_vc, {:update_objects, updates})
      {:pending, new_state}
    end


    # if req_vc == :ignore or VectorClock.leq(req_vc, server_vc) do # if not, add to pending reqs
    #   # now gather a map of keys => updated_crdts + a list of all downstream effects
    #   # to do a batch merge with the database
    #   {:ok, _updated_crdts, downstream_effects} = Db.batch_update(db, updates, acc_crdts: %{}, acc_effects: :queue.new(), update_db?: false)
    #   {:ok, :queue.to_list(downstream_effects)}
    # else
    #   new_state = add_pending_request(state, from_client, req_vc, {:update_objects, updates})
    #   {:pending, new_state}
    # end
  end

  @spec add_pending_request(t(), Types.md_client(), Types.clock(), req()) :: t()
  defp add_pending_request(
    %State{pending_reqs: pending_reqs} = state,
    from_client,
    req_vc,
    req
  ) do
    new_pending_req = [{from_client, req_vc, req} | pending_reqs]
    %State{state | pending_reqs: new_pending_req}
  end

  defp add_pending_response(%State{pending_responses: pending_responses} = state, server_vc, from_client, response) do
    vc_pending_responses = Map.get(pending_responses, server_vc, [])
    new_vc_pending_responses = [{from_client, response} | vc_pending_responses]
    new_pending_responses = Map.put(pending_responses, server_vc, new_vc_pending_responses)
    %State{state | pending_responses: new_pending_responses}
  end

  @spec split_updates_and_reads(list(pending_req())) :: {list(pending_req()), list(pending_req())}
  defp split_updates_and_reads(ready_reqs) do
    # TODO use queue or list?
    {updates, reads} =
      Enum.reduce(ready_reqs, {:queue.new(), :queue.new()}, fn {_from, _req_vc, req} = pending_req, {acc_ready_updates, acc_ready_reads} ->
        case req do
          {:update_objects, _updates} ->
            acc_ready_updates = :queue.in(pending_req, acc_ready_updates)
            {acc_ready_updates, acc_ready_reads}
          {:read_objects, _keys} ->
            acc_ready_reads = :queue.in(pending_req, acc_ready_reads)
            {acc_ready_updates, acc_ready_reads}
        end
      end)
    {:queue.to_list(updates), :queue.to_list(reads)}
  end

  defp extract_ready_responses(pending_responses, server_vc) do
    {readies, remaining_pendings} =
      Enum.split_with(pending_responses, fn {vc, _response} ->
        VectorClock.leq(vc, server_vc)
      end)
    readies = readies |> Enum.into(%{}) |> get_responses_list()
    remaining_pendings = remaining_pendings |> Enum.into(%{})
    {readies, remaining_pendings}
  end

  defp get_responses_list(pending_responses) do
    pending_responses
    |> Enum.reduce([], fn {_vc, responses}, acc ->
      Enum.into(responses, acc)
    end)
  end

  @spec extract_ready_reqs(list(pending_req()), VectorClock.t()) :: {list(pending_req()), list(pending_req())}
  defp extract_ready_reqs(pending_reqs, %VectorClock{} = server_vc) do
    Enum.reduce(pending_reqs, {[], []}, fn {_from, req_vc, _req} = pending_req, {acc_pendings, acc_readies} ->
      if VectorClock.leq(req_vc, server_vc) do
        new_acc_readies = [pending_req | acc_readies]
        {acc_pendings, new_acc_readies}
      else
        new_acc_pendings = [pending_req | acc_pendings]
        {new_acc_pendings, acc_readies}
      end
    end)
  end

  @spec increment_clock(t(), Types.md_node_id()) :: t()
  def increment_clock(%State{vc: vc} = state, node_id) do
    new_vc = VectorClock.increment(vc, node_id)
    %State{state | vc: new_vc}
  end

end
