defmodule Raft.Machine do
  alias Raft.State
  @behaviour :ra_machine

  def init(%State{} = init_state) do
    init_state
  end

  def apply(_meta, {:update_objects, updates}, state) do
    new_state = State.update_objects(state, updates)
    {new_state, :ok, []}
  end

  def read_objects(keys) do
    read_fun = fn state ->
      State.read_objects(state, keys)
    end
    Raft.Util.do_read_operation(read_fun)
  end

  def update_objects(updates) do
    command = {:update_objects, updates}
    Raft.Util.send_over_cluster(command)
  end

  

end
