defmodule CrdtServer.Db do
  alias Crdts.CRDT
  alias Minidote.Types
  alias CrdtServer.Db


  defstruct data: %{}


  def new() do
    %Db{}
  end

  @spec get(%Db{}, Types.key()) :: CRDT.crdt()
  def get(%Db{data: data}, {_key_bin, crdt_type, _bucket} = key) do
    case Map.get(data, key) do
      nil ->
        CRDT.new(crdt_type)
      crdt ->
        crdt
    end
  end


  @spec read(%Db{}, Types.key()) :: CRDT.value()
  def read(%Db{data: data}, {_key_bin, crdt_type, _bucket} = key) do
    case Map.get(data, key) do
      nil -> # no write! it's okay because it will be created again when updating it later
        new_crdt = CRDT.new(crdt_type)
        CRDT.value(crdt_type, new_crdt)
      crdt ->
        CRDT.value(crdt_type, crdt)
    end
  end



  def get_downstream_effect(%Db{} = db, {_key_bin, crdt_type, _bucket} = key, update) do
    case Map.get(db.data, key) do
      nil ->
        {:error, :not_found}
      crdt ->
        case CRDT.downstream(crdt_type, crdt, update) do
          {:ok, effect} ->
            {:ok, effect}
          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  def apply_downstream_effect(%Db{data: data} = db, {_key_bin, crdt_type, _bucket} = key, effect) do
    crdt = get(db, key)
    case CRDT.affect(crdt_type, crdt, effect) do
      {:ok, updated_crdt} ->
        updated_data = Map.put(data, key, updated_crdt)
        {:ok, %Db{db | data: updated_data}}
      {:error, reason} ->
        {:error, reason}
    end
  end
end
