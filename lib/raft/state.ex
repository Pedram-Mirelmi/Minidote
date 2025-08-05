defmodule Raft.State do
  require Logger
  alias CrdtServer.Db
  alias Raft.State
  defstruct db: %Db{}

  def new(data \\ %Db{}) do
    %State{db: data}
  end

  def read_objects(%State{db: db}, keys) do
    Db.read_objects(db, keys)
  end

  def update_objects(%State{db: db} = state, updates) do
    {:ok, new_db, _updated_crdts, _effects} = Db.batch_update(db, updates, acc_crdts: %{}, acc_effects: :queue.new(), update_db?: true)
    {:ok, %State{state | db: new_db}}
  end

end
