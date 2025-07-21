defmodule CrdtServer.State do
  require Crdts.CRDT
  alias Minidote.Types
  alias Crdts.CRDT
  alias Utility.VectorClock
  alias CrdtServer.Db
  alias CrdtServer.State

  defstruct vc: VectorClock.new(), db: Db.new(), pending_tasks: %Heap{comparator: &State.compare_pending_tasks/2}


  def new() do
    %State{}
  end


  def read_objects(
    %State{
      vc: server_clock,
      db: %Db{} = db,
      pending_tasks: %Heap{}
    } = state,
    keys,
    from,
    %VectorClock{} = request_clock
  ) do
    if VectorClock.leq(request_clock, server_clock) do
      objects = Enum.map(keys, fn key ->
        Db.read(db, key)
      end)
      {:ok, objects}
    else
      new_state = add_pending_tasks(state, from, request_clock, {:read_objects, keys})
      {:pending, new_state}
    end
  end

  def update_objects(
    %State{
      vc: server_clock,
      db: %Db{} = db,
      pending_tasks: %Heap{}
    } = state,
    updates,
    from,
    %VectorClock{} = request_clock
  ) do
    if valid_updates?(updates) do # early reject updates
      if VectorClock.leq(request_clock, server_clock) do # if not, add to pending tasks
        # now gather a map of keys => updated_crdts + a list of all downstream effects
        # to do a batch merge with the database
        {updated_map, downstream_effects} = batch_update(updates, db)

        new_data = Map.merge(db, updated_map)
        new_db = %Db{db | data: new_data}
        {:ok, %State{state | db: new_db}, downstream_effects}
      else
        new_state = add_pending_tasks(state, from, request_clock, {:update_objects, updates})
        {:pending, new_state}
      end
    else
      {:error, "Invalid Update"}
    end
  end

  defp batch_update(updates, %Db{} = db) do
    Enum.reduce(
      updates,
      {%{}, []},
      fn {{_key_bin, crdt_type, _bucket}=key, op, args}, {acc_updates, acc_effects} ->
        crdt =
          case Map.get(acc_updates, key) do
            nil -> Db.get(db, key) # not present in previous updates => get from db
            crdt -> crdt # present in previous updates => use it
          end
        {:ok, internal_effect} = CRDT.downstream(crdt_type, crdt, {op, args})
        {:ok, crdt} = CRDT.affect(crdt_type, crdt, internal_effect)
        acc_updates = Map.put(acc_updates, key, crdt)

        external_effect = {key, internal_effect}
        acc_effects = [external_effect | acc_effects]
        {acc_updates, acc_effects}
      end
    )
  end

  defp add_pending_tasks(
    %CrdtServer.State{pending_tasks: pending_tasks} = state,
    from,
    request_clock,
    tasks
  ) do
    new_pending_tasks = Heap.push(pending_tasks, {from, request_clock, tasks})
    %CrdtServer.State{state | pending_tasks: new_pending_tasks}
  end


  def compare_pending_tasks({_from1, vc1, _task1}, {_from2, vc2, _task2}) do
    VectorClock.leq(vc1, vc2)
  end

  def valid_updates?(updates) do
    Enum.reduce_while(updates, true, fn update, _ ->
      result = case update do
        {key, operation, args} ->
          valid_key?(key) and CRDT.valid_update?(elem(key, 1), operation, args)
        _ ->
          false
      end
      # result ? {:cont, true} : {:halt, false}
      if result, do: {:cont, true}, else: {:halt, false}
    end)
  end

  def valid_key?(key) do
    case key do
      {key_bin, type, bucket} when is_binary(key_bin) and CRDT.valid_type?(type) and is_binary(bucket) ->
        true
      _other ->
        false
    end
  end

end
