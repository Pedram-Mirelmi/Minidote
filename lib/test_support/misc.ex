defmodule TestSupport.Misc do

  @moduledoc """
  A simple helper module to programmatically increment CRDT counters on a node using :rpc
  during test scenarios.

  Useful for simulating concurrent or sequential counter updates, either in isolation or
  under load.

  ## Functions
    - `increment_counter(key, times, amount, opts \\ [])`
      – Increments a counter `times` times by `amount`. Can run in parallel (default)
        or synchronously.
      - `opts[:respond_to]` – optional PID to notify when done via `{node(), :done}` message
      - `opts[:parallel]` – whether to spawn in a separate process (default: `true`)
"""



  require Logger
  def increment_counter(key, times, amount, opts \\ []) do
    respond_to = Keyword.get(opts, :respond_to, nil)
    parallel = Keyword.get(opts, :parallel, true)
    updates = [{key, :increment_by, [amount]}]
    fun = fn  ->
      # Logger.debug("on node #{inspect(node())} started updating")
      Enum.each(1..times, fn _ ->
        Process.sleep(1)
        MinidoteApi.update_objects(updates)
      end)
      if respond_to != nil do
        send(respond_to, {node(), :done})
      end
    end
    if parallel do
      spawn(fun)
    else
      fun.()
    end
    :ok
  end
end
