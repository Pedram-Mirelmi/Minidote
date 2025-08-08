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
  - **Vector Clock (`vc`)**: Tracks causal history of all received updates from remote nodes. But It just stores it! Does not apply any change! It's CrdtServer's responsibility.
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


  defstruct vc: VectorClock.new(), db: Db.new(), pending_reqs: [], pend_up_resps: :queue.new()

  @type t() :: %State{
          vc: VectorClock.t(),
          db: Db.t(),
          pending_reqs: list(pending_req()),
          pend_up_resps: %{%VectorClock{} => []}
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
          {:ok, t(), list(Types.external_effect())}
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
      {_updated_crdts, downstream_effects} = Db.batch_update(db, updates, update_db?: false)
      new_state = enqueue_pending_response(state, from_client, {:ok, server_vc})
      {:ok, new_state, downstream_effects}
    else
      new_state = add_pending_request(state, from_client, req_vc, {:update_objects, updates})
      {:pending, new_state}
    end
  end



  @spec apply_downstream_effect(
          t(),
          list(Types.external_effect())
        ) :: {t(), list(Types.delayed_response()), list(Types.external_effect())}
  def apply_downstream_effect(%State{db: db, pending_reqs: pending_reqs, vc: server_vc} = state, effects) do
    updated_crdts1 = Db.batch_apply(db, effects, acc_crdts: %{}, update_db?: false)
    {new_pending_reqs, ready_reqs} = extract_ready_reqs(pending_reqs, server_vc)
    {updates, reads} = split_updates_and_reads(ready_reqs)
    {updated_crdts2, triggered_effects, update_responses} = perform_pending_updates(updates, updated_crdts1, db, server_vc)

    new_db = Db.direct_update(db, updated_crdts2)

    all_responses = generate_response_from_reads(reads, update_responses, new_db, server_vc)

    new_state = %State{state | db: new_db, pending_reqs: new_pending_reqs}

    {new_state, Enum.reverse(all_responses), Enum.reverse(triggered_effects)}
  end

  def perform_pending_updates(updates, acc_crdts, db, server_vc) do
    Enum.reduce(
        updates,
        {acc_crdts, [], []},
        fn {from_client, _req_vc, {:update_objects, updates}}, {acc_updated_crdts, acc_effects, acc_responses} ->
          {new_acc_updated_crdts, new_acc_effects} = Db.batch_update(db, updates, acc_crdts: acc_updated_crdts, acc_effects: acc_effects, update_db?: false)
          new_acc_responses = [{from_client, {:ok, server_vc}} | acc_responses] # later we'll respond `from` with: `:ok`
          {new_acc_updated_crdts, new_acc_effects, new_acc_responses}
        end
      )
  end

  def generate_response_from_reads(reads, acc_responses_q, db, server_vc) do
    Enum.reduce(
        reads,
        acc_responses_q,
        fn {from_client, _req_vc, {:read_objects, keys}}, acc_responses ->
          objects = Db.read_objects(db, keys)
          new_acc_responses_q = [{from_client, {:ok, objects, server_vc}} | acc_responses] # later we'll respond `from` with read objects
          new_acc_responses_q
        end
      )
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

  def enqueue_pending_response(%State{pend_up_resps: pend_resps} = state, from_client, resp) do
    %State{state | pend_up_resps: :queue.in({from_client, resp}, pend_resps)}
  end

  def dequeue_pend_resp(%State{pend_up_resps: pend_resps} = state) do
    case :queue.out(pend_resps) do
      {:empty, _} -> :empty
      {{:value, pend_resp}, new_pend_resps} -> {:ok, %State{state | pend_up_resps: new_pend_resps}, pend_resp}
    end
  end

  @spec split_updates_and_reads(list(pending_req())) :: {list(pending_req()), list(pending_req())}
  defp split_updates_and_reads(ready_reqs) do
    {updates, reads} = Enum.split_with(
      ready_reqs,
      fn {_from_client, _req_vc, req} ->
        elem(req, 0) == :update_objects
      end
    )

    {updates, reads}
  end

  @spec extract_ready_reqs(list(pending_req()), VectorClock.t()) :: {list(pending_req()), list(pending_req())}
  defp extract_ready_reqs(pending_reqs, %VectorClock{} = server_vc) do
    {readies, remaining_pendings} = Enum.split_with(
      pending_reqs,
      fn {_from_client, req_vc, _req} ->
        VectorClock.leq(req_vc, server_vc)
      end
    )

    {remaining_pendings, readies}
  end

  @spec increment_clock(t(), Types.md_node_id()) :: t()
  def increment_clock(%State{vc: vc} = state, node_id) do
    new_vc = VectorClock.increment(vc, node_id)
    %State{state | vc: new_vc}
  end

  def increment_my_clock(%State{vc: vc} = state) do
    new_vc = VectorClock.increment(vc, Utility.get_node_id())
    %State{state | vc: new_vc}
  end

end
