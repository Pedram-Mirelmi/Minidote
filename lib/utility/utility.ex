defmodule Utility do

  @type node_id() :: {atom(), }
  @type unique_id() :: {node_id(), integer()}

  @spec generate_unique_id() :: {atom(), integer()}
  def generate_unique_id() do
    {get_node_id(), System.unique_integer([:monotonic])}
  end

  def get_node_id() do
    {node(), Application.get_env(:minidote, :uuid_seed, "uuid")}
  end
end
