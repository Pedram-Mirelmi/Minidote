defmodule MinidoteApi do
  require Logger
  alias Crdts.Map_OR_OB
  alias Crdts.CRDT
  require Crdts.CRDT
  alias Minidote.Types
  alias CrdtServer

  @moduledoc """
  The `MinidoteApi` module provides the **public API** for interacting with the Minidote database.

  It exposes two primary functions:
  - `read_objects/2` — fetches the values of a list of CRDT objects (could be one).
  - `update_objects/2` — applies updates to a list of CRDT objects atomically (could be one).

  ### Responsibilities:
  - Dispatches requests to the correct subsystem based on key space:
    - **Eventual Consistency (EC)** requests are forwarded to the CRDT server.
    - **Strong Consistency (SC)** requests are forwarded to the Raft state machine.
  - Ensures keys and updates are valid (type-safe and homogeneous).
  - Transforms keys and updates into the appropriate format (turning crdt atom types into their module types)
  - Enforces that EC and SC keys cannot be mixed in the same request.

  ### Key Concepts:
  - **Key space separation**:
    - Keys starting with `"sc_"` are handled using strong consistency (Raft).
    - All other keys are handled via the CRDT path.
  - **Validation logic**:
    - Ensures all keys in a single request belong to the same consistency model.
    - Rejects empty, malformed input data and mixed keys.
  - **Session guarantees**:
    - Clocks returned by each operation can be passed into the next call to enforce causal session order.

  ### API Summary:
  - `read_objects(keys, clock)` → `{:ok, values}` or `{:error, reason}`
  - `update_objects(updates, clock)` → `{:ok, new_clock}` or `{:error, reason}`
  - `leave_cluster()` → Triggers clean local CRDT shutdown. It flushes the messages all the way down
     and stops GenServers in each layer.

  ### Clock Semantics:
  - Passing `:ignore` means no session guarantees are required.
  - Otherwise, a vector clock can be passed to ensure causal session ordering.

  See also: `CrdtServer`, `Raft.Machine`, `Minidote.Types`, `Crdts.CRDT`
  """


  @spec read_objects(any(), Types.clock() | :ignore) :: {:ok, list(CRDT.value())} | {:error, Types.reason()}
  def read_objects(keys, clock \\ :ignore) do
    case validate_keys(keys) do
      {:ec, transformed_keys} ->
        {objects, vc} = CrdtServer.read_objects(transformed_keys, clock);
        {:ok, objects, vc}
      {:sc, transformed_keys} ->
        Raft.Machine.read_objects(transformed_keys)
      :empty ->
        {:error, :empty_keys}
      :invalid ->
        {:error, :invalid_keys}
    end
  end

  @spec update_objects(list(term()), Types.clock() | :ignore) :: {:ok, Types.clock()} | {:error, Types.reason()}
  def update_objects(updates, clock \\ :ignore) do
    case validate_updates(updates) do
      {:sc, transformed_updates} ->
        case Raft.Machine.update_objects(transformed_updates) do
          {:ok, :ok} ->
            {:ok, :nilclock}
          {:error, reason} ->
            {:error, reason}
          :timeout ->
            {:error, :timeout}
        end
      {:ec, transformed_updates} ->
        {:ok, new_clock} = CrdtServer.update_objects(transformed_updates, clock)
        {:ok, new_clock}
      :invalid ->
        {:error, :invalid_updates}
      :empty ->
        {:error, :empty_updates}
    end
  end

  @spec leave_cluster() :: any()
  def leave_cluster() do
    CrdtServer.leave_cluster()
  end

  # def update_type()

  @spec validate_updates(term()) :: {:ec, list(Types.external_update())} | {:sc, list(Types.external_update())} | :empty | :invalid
  def validate_updates(updates) do
    case updates do
      [] ->
        :empty
      [head | _tail] ->
        case validate_update(head) do
          {key_space, _transformed_update} when key_space in [:ec, :sc] ->
            validation_result =
              Enum.reduce_while(updates, [], fn update, acc_transformed_updates ->
                case validate_update(update) do
                  {^key_space, transformed_update} ->
                    {:cont, [transformed_update | acc_transformed_updates]}
                  _ ->
                    {:halt, :invalid}
                end
              end)
            if is_list(validation_result) do
              {key_space, validation_result |> Enum.reverse()}
            else
              :invalid
            end
          _ ->
            :invalid
        end
      _ ->
        :invalid
    end
  end

  @spec validate_update(term()) :: {Types.key_space(), Types.external_update()} | :invalid
  def validate_update(update) do
    case update do
      {key, operation, args} ->
        case validate_key(key) do
          {key_space, transformed_key} when key_space in [:ec, :sc] ->
            {_key_bin, crdt_type, _bucket} = transformed_key
            if CRDT.valid_update?(crdt_type, {operation, args}) do
              {key_space, {transformed_key, operation, args}}
            else
              :invalid
            end
          _ ->
            :invalid
        end
      {key, map_update} ->
        case validate_key(key) do
          {key_space, {_key_bin, crdt_type, _bucket}=transformed_key} when crdt_type == Map_OR_OB and key_space in [:ec, :sc] ->
            if Map_OR_OB.valid_update?(map_update) do
              {key_space, {transformed_key, map_update}}
            else
              :invalid
            end
        end
      _ ->
        :invalid
    end
  end

  @spec validate_keys(term()) :: {Types.key_space(), list(Types.key())} | :empty | :invalid
  def validate_keys(keys) do
    case keys do
      [head | _tail] ->
        case validate_key(head) do
          {first_type, _first_transformed_key} ->
            validation_result =
              Enum.reduce_while(keys, [], fn key, acc_transformed_keys ->
                case validate_key(key) do
                  {^first_type, transformed_key} ->
                    {:cont, [transformed_key | acc_transformed_keys]}
                  _ ->
                    {:halt, {:invalid, nil}}
                end
              end)
            if is_list(validation_result) do
              {first_type, validation_result |> Enum.reverse()}
            else
              :invalid
            end
            _ ->
              :invalid
        end
      [] ->
        :empty
      _ ->
        :invalid
    end
  end

  @spec validate_key(term()) :: {Types.key_space(), Types.key()} | :invalid
  def validate_key(key) do
    case key do
      {key_bin, crdt_atom, bucket} when is_binary(key_bin) and CRDT.is_valid_atom_type?(crdt_atom) ->
        if key_bin |> String.starts_with?("sc_") do
          {:sc, {key_bin, CRDT.crdt_type(crdt_atom), bucket}}
        else
          {:ec, {key_bin, CRDT.crdt_type(crdt_atom), bucket}}
        end
      _ ->
        :invalid
    end
  end

end
