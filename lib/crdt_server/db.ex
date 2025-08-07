defmodule CrdtServer.Db do
  alias Crdts.CRDT
  alias Minidote.Types
  alias CrdtServer.Db

  @moduledoc """
  The `CrdtServer.Db` module is the in-memory key-value store for CRDT objects in Minidote.

  It stores CRDTs by key and provides efficient **batched** functions for both:
  - Applying client updates (generating downstream effects), and
  - Applying remote downstream effects on CRDTs.

  ### Primary capability:
  - Perform batch operations that allows them to resume each other's work on each other's results.
    On a upcoming remote effect, pending requests might trigger generate new effects
    which must be applied on the work of the previous remote effects.
    See `batch_update/3` and `batch_apply/3` and their `acc_crdts` and `acc_effects` options.
    See also the inner Enum.reduce loop in the `apply_downstream_effect/3` from `CrdtServer.State`.

    This allows for a high level of code reuse and efficiency, as it avoids unnecessary
    intermediate map merges with the main CRDT map.

  ### Responsibilities:
  - Initialize and maintain a `data` map of `{key => CRDT}`.
  - Provide batched interfaces to apply updates (`batch_update/3`) and effects (`batch_apply/3`)
    with ability to resume work on each other's results
  - Generate downstream effects during updates using the `CRDT.downstream/3` callback.
  - Apply effects using `CRDT.affect/3` to update local CRDT state.

  ### Key Concepts:
  - **acc_crdts**: Intermediate CRDTs modified in the current transaction.
  - **acc_effects**: Queue of generated effects (for broadcast).
  - Supports reusing intermediate results during multi-step operations.

  ### API Summary:
  - `new/0`: Initializes an empty database.
  - `get/2`: Fetches a CRDT by key (returns initial value if not present).
  - `read/2`, `read_objects/2`: Reads CRDT values.
  - `batch_update/3`: Applies user updates, generates and returns effects.
  - `batch_apply/3`: Applies incoming downstream effects from the network.

  Used internally by `CrdtServer.State` to maintain and update replica state.

  See also: `CrdtServer.State`, `Crdts.CRDT`
  """



  defstruct data: %{}

  @type t() :: %Db{data: %{Types.key() => CRDT.crdt()}}

  @spec new() :: %CrdtServer.Db{data: %{}}
  def new() do
    %Db{}
  end

  @spec direct_update(t(), Types.crdt_map()) :: t()
  def direct_update(%Db{data: data} = db, crdts_map) do

    crdts_in_db_form = Enum.reduce(crdts_map, %{}, fn {{key_bin, crdt_type, bucket}, crdt}, acc_in_db_form ->
      Map.update(acc_in_db_form, bucket, %{{key_bin, crdt_type} => crdt}, fn bucket_data ->
        Map.put(bucket_data, {key_bin, crdt_type}, crdt)
      end)
    end)

    new_data =
      Map.merge(data, crdts_in_db_form, fn _bucket, bucket_data1, bucket_data2 ->
        Map.merge(bucket_data1, bucket_data2)
      end)

    %Db{db | data: new_data}
  end

  @spec get(t(), Types.key()) :: CRDT.crdt()
  def get(%Db{data: data}, {key_bin, crdt_type, bucket}) do
    crdt = data
      |> Map.get(bucket, %{})
      |> Map.get({key_bin, crdt_type}, CRDT.new(crdt_type))

    crdt

  end

  @spec read_objects(t(), list(Types.key())) :: list(CRDT.value())
  def read_objects(db, keys) do
    Enum.map(keys, fn key ->
        Db.read(db, key)
    end)
  end

  @spec read(t(), Types.key()) :: CRDT.value()
  def read(%Db{data: data}, {key_bin, crdt_type, bucket} = _key) do
    crdt = data
      |> Map.get(bucket, %{})
      |> Map.get({key_bin, crdt_type}, CRDT.new(crdt_type))

    CRDT.value(crdt_type, crdt)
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
  @spec batch_apply(t(), list(Types.external_effect()), any()) ::
    {Types.crdt_map()}
    | {t(), Types.crdt_map()}
  def batch_apply(db, effects, opts \\ []) do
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
      {direct_update(db, updated_crdts), updated_crdts}
    else
      updated_crdts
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
  @spec batch_update(t(), list(Types.external_update())) ::
          {Types.crdt_map(), Types.effects_queue()}
          | {t(), Types.crdt_map(), Types.effects_queue()}
  def batch_update(db, updates, opts \\ []) do
    acc_crdts = Keyword.get(opts, :acc_crdts, %{})
    acc_effects = Keyword.get(opts, :acc_effects, [])
    update_db? = Keyword.get(opts, :update_db?, true)
    {updated_crdts, downstream_effects} =
      Enum.reduce(
        updates,
        {acc_crdts, acc_effects},
        fn {{_key_bin, crdt_type, _bucket}=key, op, args}, {acc_updated_crdts, acc_effects} ->
          crdt =
            case Map.get(acc_updated_crdts, key) do
              nil -> Db.get(db, key) # not present in previous updates => get from db
              crdt -> crdt # present in previous updates => use it
            end
          {:ok, internal_effect} = CRDT.downstream(crdt_type, crdt, {op, args})
          {:ok, crdt} = CRDT.affect(crdt_type, crdt, internal_effect)
          acc_updated_crdts = Map.put(acc_updated_crdts, key, crdt)

          external_effect = {key, internal_effect}
          acc_effects = [external_effect | acc_effects]
          # acc_effects = [external_effect | acc_effects]
          {acc_updated_crdts, acc_effects}
        end
      )
    if update_db? do
      {direct_update(db, updated_crdts), updated_crdts, downstream_effects}
    else
      {updated_crdts, downstream_effects}
    end
  end

end
