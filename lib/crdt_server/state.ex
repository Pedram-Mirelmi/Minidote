defmodule CrdtServer.State do
  alias Utility.VectorClock

  defstruct vc: VectorClock.new()


end
