defmodule TestSupport.Misc do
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
