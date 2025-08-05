defmodule CrdtServer.State do
  require Crdts.CRDT
  alias Minidote.Types
  alias Utility.VectorClock
  alias CrdtServer.Db
  alias CrdtServer.State

  defstruct vc: VectorClock.new(), db: Db.new(), pending_reqs: []


  @spec new() :: %CrdtServer.State{
          db: %CrdtServer.Db{data: %{}},
          pending_reqs: [],
          vc: %Utility.VectorClock{v: %{}}
        }
  def new() do
    %State{}
  end


  @spec apply_downstream_effect(
          %CrdtServer.State{},
          Types.md_node_id(),
          list(Types.external_effect())
        ) :: {:ok, %CrdtServer.State{}, list(Types.delayed_response()), list(Types.external_effect())}
  def apply_downstream_effect(%State{db: db, pending_reqs: pending_reqs} = state, from, effects) do
    %State{vc: new_server_vc} = new_state = increment_clock(state, from)
    {:ok, updated_crdts} = Db.batch_apply(db, effects, acc_crdts: %{}, update_db?: false)
    {new_pending_reqs, ready_reqs} = extract_ready_reqs(pending_reqs, new_server_vc)
    {updates, reads} = split_updates_and_reads(ready_reqs)
    {new_updated_crdts, new_effects, responses} =
      Enum.reduce(
        updates,
        {updated_crdts, :queue.new(), :queue.new()},
        fn {from_client, _req_vc, {:update_objects, updates}}, {acc_updated_crdts, acc_effects, acc_responses} ->
          {:ok, new_updated_crdts, new_acc_effects} = Db.batch_update(db, updates, acc_crdts: acc_updated_crdts, acc_effects: acc_effects, update_db?: false)
          new_acc_responses = :queue.in({from_client, :ok}, acc_responses) # later we'll respond `from` with: `:ok`
          {new_updated_crdts, new_acc_effects, new_acc_responses}
        end
      )
    new_db = Db.direct_update(db, new_updated_crdts)
    new_state = %State{new_state | db: new_db, vc: new_server_vc, pending_reqs: new_pending_reqs}
    new_responses =
      Enum.reduce(
        reads,
        responses,
        fn {from, _req_vc, {:read_objects, keys}}, acc_responses ->
          objects = Db.read_objects(new_db, keys)
          new_acc_responses = :queue.in({from, objects}, acc_responses) # later we'll respond `from` with read objects
          new_acc_responses
        end
      )
    {:ok, new_state, :queue.to_list(new_responses), :queue.to_list(new_effects)}
  end

  @spec read_objects(%CrdtServer.State{}, list(Types.key()), Types.md_client(), Types.clock()) ::
          {:ok, list()}
          | {:pending, %CrdtServer.State{}}
  def read_objects(
    %State{
      vc: server_vc,
      db: %Db{} = db,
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

  @spec update_objects(%CrdtServer.State{}, list(Types.external_update()), Types.md_client(), Types.clock()) ::
          {:error, Types.reason()}
          | {:pending, %CrdtServer.State{}}
          | {:ok, %CrdtServer.State{}, list(Types.external_effect())}
  def update_objects(
    %State{
      vc: server_vc,
      db: %Db{} = db,
    } = state,
    updates,
    from_client,
    req_vc
  ) do
    if req_vc == :ignore or VectorClock.leq(req_vc, server_vc) do # if not, add to pending tasks
      # now gather a map of keys => updated_crdts + a list of all downstream effects
      # to do a batch merge with the database
      {:ok, new_db, _updated_crdts, downstream_effects} = Db.batch_update(db, updates, acc_crdts: %{}, acc_effects: :queue.new(), update_db?: true)
      new_vc = VectorClock.increment(server_vc, node())
      {:ok, %State{state | db: new_db, vc: new_vc}, :queue.to_list(downstream_effects)}
    else
      new_state = add_pending_request(state, from_client, req_vc, {:update_objects, updates})
      {:pending, new_state}
    end
  end

  defp add_pending_request(
    %CrdtServer.State{pending_reqs: pending_reqs} = state,
    from_client,
    req_vc,
    tasks
  ) do
    # new_pending_tasks = Heap.push(pending_reqs, {from_client, req_vc, tasks})
    new_pending_tasks = [{from_client, req_vc, tasks} | pending_reqs]
    %CrdtServer.State{state | pending_reqs: new_pending_tasks}
  end

  defp split_updates_and_reads(ready_reqs) do
    # TODO use queue or list?
    {updates, reads} =
      Enum.reduce(ready_reqs, {:queue.new(), :queue.new()}, fn {_from, _req_vc, tasks} = req, {acc_ready_updates, acc_ready_reads} ->
        case tasks do
          {:update_objects, _updates} ->
            acc_ready_updates = :queue.in(req, acc_ready_updates)
            {acc_ready_updates, acc_ready_reads}
          {:read_objects, _keys} ->
            acc_ready_reads = :queue.in(req, acc_ready_reads)
            {acc_ready_updates, acc_ready_reads}
        end
      end)
    {:queue.to_list(updates), :queue.to_list(reads)}
  end

  defp extract_ready_reqs(pending_reqs, %VectorClock{} = server_vc) do
    Enum.reduce(pending_reqs, {[], []}, fn {_from, req_vc, _tasks} = req, {acc_pendings, acc_readies} ->
      if VectorClock.leq(req_vc, server_vc) do
        new_acc_readies = [req | acc_readies]
        {acc_pendings, new_acc_readies}
      else
        new_acc_pendings = [req | acc_pendings]
        {new_acc_pendings, acc_readies}
      end
    end)
  end

  @spec increment_clock(%State{:vc => map(), :db => any(), pending_reqs: any()}, Types.md_node_id()) :: %State{:vc => map(), :db => any(), pending_reqs: any()}
  defp increment_clock(%State{vc: vc} = state, node_id) do
    new_vc = VectorClock.increment(vc, node_id)
    %State{state | vc: new_vc}
  end

  def pending_req_leq?({_from1, vc1, _task1}, {_from2, vc2, _task2}) do
    VectorClock.leq(vc1, vc2)
  end


end
