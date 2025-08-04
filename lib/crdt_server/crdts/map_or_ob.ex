defmodule Crdts.Map_OR_OB do
  defstruct entries: %{}, deletes: MapSet.new()
  @behaviour Crdts.CRDT
  require Logger
  alias Crdts.Register_MV_OB
  alias Crdts.CRDT
  alias Crdts.Map_OR_OB

  @type internal_key :: term()
  @type key :: {CRDT.crdt_atom_type(), internal_key()}

  @type value :: map()

  @type internal_update :: {:update, key(), CRDT.internal_update()} | {:delete, key()}

  @type internal_effect :: {:update, key(), CRDT.internal_effect()} | {:delete, key()}


  @impl true
  def new() do
    %Map_OR_OB{}
  end
  
  @impl true
  def value(%Map_OR_OB{entries: entries, deletes: deletes}) do
    entries |>
    Enum.reduce(%{}, fn {k, v}, acc_map ->
      if MapSet.member?(deletes, k) do
        acc_map
      else
        Map.put(acc_map, k, CRDT.value(v.__struct__, v))
      end
    end)
  end

  @impl true
  def downstream(%Map_OR_OB{entries: entries}, {:update, {crdt_atom, _internal_key} = key, nested_update} = _update) do
    crdt_type = CRDT.crdt_type(crdt_atom)
    crdt_value = Map.get(entries, key, crdt_type.new())
    {:ok, nested_effect} = CRDT.downstream(crdt_type, crdt_value, nested_update)
    {:ok, {:update, key, nested_effect}}
  end

  @impl true
  def downstream(%Map_OR_OB{}, {:delete, key}) do
    {:ok, {:delete, key}}
  end

  @impl true
  def valid_update?(internal_update) do
    case internal_update do
      {:update, {crdt_atom, _internal_key} = _key, nested_internal_update} ->
        if CRDT.valid_atom_type(crdt_atom) do
          crdt_type = CRDT.crdt_type(crdt_atom)
          CRDT.valid_update?(crdt_type, nested_internal_update)
        else
          false
        end
      {:delete, {crdt_atom, _internal_key} = _key} ->
        if CRDT.valid_atom_type(crdt_atom) do
          true
        else
          false
        end
      _other ->
        false
    end
  end

  @impl true
  def valid_effect?(internal_effect) do
    case internal_effect do
      {:update, {crdt_atom, _internal_key} = _key, nested_effect} ->
        if CRDT.valid_atom_type(crdt_atom) do
          crdt_type = CRDT.crdt_type(crdt_atom)
          CRDT.valid_effect?(crdt_type, nested_effect)
        else
          false
        end
      {:delete, {crdt_atom, _internal_key} = _key} ->
        CRDT.valid_atom_type(crdt_atom)
      _other ->
        false
    end
  end

  @impl true
  def affect(%Map_OR_OB{entries: entries, deletes: deletes} = map_crdt, {:update, {crdt_atom, _internal_key}=key, nested_effect} = _effect) do
    if not MapSet.member?(deletes, key) do
      crdt_type = CRDT.crdt_type(crdt_atom)
      crdt_value = Map.get(entries, key, CRDT.new(crdt_type))
      {:ok, new_crdt_value} = CRDT.affect(crdt_type, crdt_value, nested_effect)
      new_entries = Map.put(entries, key, new_crdt_value)
      new_map_crdt = %Map_OR_OB{map_crdt | entries: new_entries}
      {:ok, new_map_crdt}
    else
      {:ok, map_crdt}
    end
  end

  @impl true
  def affect(%Map_OR_OB{entries: entries, deletes: deletes} = map_crdt, {:delete, key}) do
    if Map.has_key?(entries, key) do
      new_deletes = MapSet.put(deletes, key)
      new_entries = Map.delete(entries, key)
      new_map_crdt = %Map_OR_OB{map_crdt | deletes: new_deletes, entries: new_entries}
      {:ok, new_map_crdt}
    else
      Logger.warning("In map-or-ob deleted non-existing key: #{inspect(key)}")
      {:ok, map_crdt}
    end
  end

  @impl true
  def equal?(%Map_OR_OB{} = m1, %Map_OR_OB{} = m2) do
    m1.entries == m2.entries and m1.deletes == m2.deletes
  end

  @impl true
  def require_state_downstream?({:update, _key_and_type, _nested_update}) do
    true
  end

  @impl true
  def require_state_downstream?({:delete, _key_and_type}) do
    false
  end
end
