defmodule CrdtServer.Db do
  alias Crdts.CRDT
  alias Minidote.Types
  alias CrdtServer.Db


  defstruct data: %{}


  @spec new() :: %CrdtServer.Db{data: %{}}
  def new() do
    %Db{}
  end

  @spec direct_update(%CrdtServer.Db{}, Types.crdt_map()) :: %CrdtServer.Db{}
  def direct_update(%Db{data: data} = db, crdts_map) do
    %Db{db | data: Map.merge(data, crdts_map)}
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

  @spec read_objects(%Db{}, list(Types.key())) :: list(CRDT.value())
  def read_objects(%Db{} = db, keys) do
    Enum.map(keys, fn key ->
        Db.read(db, key)
    end)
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


  @doc """
    Does batch apply downstream-effects in `effects` parameter.
    When applying, it first tries to use crdts in `acc_crdts` and update them instead of fetching them from db. As
    this would overwrite previous updates and work.
    Then prepend generated effects to `acc_effects`
    In the end, it will update db if `update_db?` is set and return accordingly

    The reason behind using `acc_crdts` is that this function might be called multiple times as
    part of a bigger transaction or update procedure, that requires gathering all the effects
    and continue work on the same crdts.
  """
  @spec batch_apply(%CrdtServer.Db{}, list(Types.external_effect()), any()) ::
    {:ok, Types.crdt_map()}
    | {:ok, %CrdtServer.Db{}, Types.crdt_map()}
  def batch_apply(%Db{data: data} = db, effects, opts \\ []) do
    acc_crdts = Keyword.get(opts, :acc_crdts, %{})
    update_db? = Keyword.get(opts, :update_db?, true)
    # when applying first tries to apply to crdts in crdts map.
    updated_crdts = Enum.reduce(
      effects,
      acc_crdts,
      fn {{_key_bin, crdt_type, _bucket}=key, internal_effect}, acc_updated_crdts ->
        crdt =
          case Map.get(acc_updated_crdts, key) do
            nil -> get(db, key) # not present in previous ones => get from db (initial if not present!)
            crdt -> crdt
          end
          {:ok, crdt} = CRDT.affect(crdt_type, crdt, internal_effect)
          acc_updated_crdts = Map.put(acc_updated_crdts, key, crdt)
          acc_updated_crdts
      end
    )
    if update_db? do
      {:ok, %Db{data: Map.merge(data, updated_crdts)}, updated_crdts}
    else
      {:ok, updated_crdts}
    end
  end


  @doc """
    Does batch updates using updates in `updates` parameter.
    When updating, it first tries to use crdts in `acc_crdts` and update them instead of fetching them from db.
    Then prepend generated effects to `acc_effects`
    In the end, it will update db if `update_db?` is set and return accordingly

    The reason behind using `acc_crdts` and `acc_effects` is that this function might be called multiple times as
    part of a bigger transaction or update procedure, that requires gathering all the effects
    and continue work on the same crdts instead of rewriting previous updates by fetching from db.
  """
  @spec batch_update(%CrdtServer.Db{}, list(Types.external_update())) ::
          {:ok, Types.crdt_map(), Types.effects_queue()}
          | {:ok, %CrdtServer.Db{}, Types.crdt_map(), Types.effects_queue()}
  def batch_update(%Db{data: data} = db, updates, opts \\ []) do
    acc_crdts = Keyword.get(opts, :acc_crdts, %{})
    acc_effects = Keyword.get(opts, :acc_effects, :queue.new())
    update_db? = Keyword.get(opts, :update_db?, true)
    {updated_crdts, downstream_effects} =
      Enum.reduce(
        updates,
        {acc_crdts, acc_effects},
        fn {{_key_bin, crdt_type, _bucket}=key, op, args}, {acc_updated_crdts, acc_effects} ->
          crdt =
            case Map.get(acc_updated_crdts, key) do
              nil -> get(db, key) # not present in previous updates => get from db
              crdt -> crdt # present in previous updates => use it
            end
          {:ok, internal_effect} = CRDT.downstream(crdt_type, crdt, {op, args})
          {:ok, crdt} = CRDT.affect(crdt_type, crdt, internal_effect)
          acc_updated_crdts = Map.put(acc_updated_crdts, key, crdt)

          external_effect = {key, internal_effect}
          acc_effects = :queue.in(external_effect, acc_effects)
          # acc_effects = [external_effect | acc_effects]
          {acc_updated_crdts, acc_effects}
        end
      )
    if update_db? do
      {:ok, %Db{db | data: Map.merge(data, updated_crdts)}, updated_crdts, downstream_effects}
    else
      {:ok, updated_crdts, downstream_effects}
    end
  end

end
