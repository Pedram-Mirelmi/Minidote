defmodule MinidoteApi do
  require Logger
  alias Crdts.CRDT
  require Crdts.CRDT
  alias Minidote.Types
  alias CrdtServer

  @spec read_objects(list(term()), Types.clock() | :ignore) :: {:ok, list(CRDT.value())} | {:error, Types.reason()}
  def read_objects(keys, clock \\ :ignore) do
    case validate_keys(keys) do
      {:ec, transformed_keys} ->
        objects = CrdtServer.read_objects(transformed_keys, clock);
        {:ok, objects}
      {:sc, transformed_keys} ->
        objects = Raft.Machine.read_objects(transformed_keys)
        {:ok, objects}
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
          {:ok, reply} ->
            {:error, reply}
          {:error, reason} ->
            {:error, reason}
          {:timeout, _} ->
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

  def leave_cluster() do
    CrdtServer.leave_cluster()
  end

  # def update_type()

  @spec validate_updates(list(term())) :: {:ec, list(Types.external_update())} | {:sc, list(Types.external_update())} | :empty | :invalid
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
      _ ->
        :invalid
      end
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
