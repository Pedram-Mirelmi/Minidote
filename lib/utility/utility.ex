defmodule Utility do

  @type msg_id() :: {node(), integer()}

  @spec generate_unique_id() :: {atom(), integer()}
  def generate_unique_id() do
    {node(), System.unique_integer([:monotonic])}
  end
end
