defmodule Raft.Machine do
  require Logger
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
      Logger.debug("here!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!! on node: #{inspect(node())} state: #{inspect(state)}")

      State.read_objects(state, keys)
    end
    Raft.Util.do_read_operation(read_fun)
  end

  def update_objects(updates) do
    command = {:update_objects, updates}
    Raft.Util.send_over_cluster(command)
  end



end
