defmodule Raft.Machine do
  require Logger
  alias Minidote.Types
  alias Raft.State
  @behaviour :ra_machine

  def init(_conf) do
    # Logger.debug("Raft machine initialized on node: #{inspect(node())} with state: #{inspect(init_state)}")
    # {:ok, init_state, []}
    %State{}
  end

  def apply(_meta, {:update_objects, updates}, state) do
    {:ok, new_state} = State.update_objects(state, updates)
    {new_state, :ok, []}
  end

  def read_objects(keys) do
    read_fun = fn state ->
      State.read_objects(state, keys)
    end
    case Raft.Util.do_read_operation(read_fun) do
      {:ok, reply} ->
        {:ok, reply}
      {:error, reason} ->
        {:error, reason}
      {:timeout, _server_id} ->
        {:error, :timeout}
      end
    Raft.Util.do_read_operation(read_fun)
  end

  @spec update_objects(list(Types.external_update())) :: {:error, any()} | {:ok, any()} | :timeout
  def update_objects(updates) do
    command = {:update_objects, updates}
    Raft.Util.send_over_cluster(command)
  end



end
