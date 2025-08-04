defmodule MinidoteApi do
  require Logger
  alias Crdts.CRDT
  require Crdts.CRDT
  alias Minidote.Types
  alias CrdtServer

  @spec read_objects(list(Types.key()), Types.clock() | :ignore) :: {:ok, list(CRDT.crdt())} | {:error, Types.reason()}
  def read_objects(keys, clock \\ :ignore) do
    if Enum.all?(keys, &valid_key?/1) do
      objects = CrdtServer.read_objects(keys, clock);
      {:ok, objects}
    else
      {:error, "Invalid key list"}
    end
  end

  @spec update_objects(list(Types.external_update()), Types.clock() | :ignore) :: {:ok, Types.clock()} | {:error, Types.reason()}
  def update_objects(updates, clock \\ :ignore) do
    if valid_updates?(updates) do
      # Logger.debug("here! on node #{inspect(node())}")

      {:ok, new_clock} = CrdtServer.update_objects(updates, clock);
      {:ok, new_clock}
    else
      {:error, "Invalid update list"}
    end
  end

  def leave_cluster() do
    CrdtServer.leave_cluster()
  end

  defp valid_updates?(updates) do
    is_list(updates)
    and length(updates) != 0
    and Enum.all?(updates, fn update ->
          case update do
            {key, operation, args} ->
              valid_key?(key) and CRDT.valid_update?(elem(key, 1), {operation, args})
            _ ->
              false
          end
        end)
  end

  defp valid_key?(key) do
    case key do
      {key_bin, type, bucket} when is_binary(key_bin) and CRDT.is_valid_type?(type) and is_binary(bucket) ->
        true
      _other ->
        false
    end
  end

end
