defmodule Minidote.Test do
  require Logger

  def run_func(fun) do
    Logger.debug("on node #{inspect(node())} running function: #{inspect(fun)}")
    fun.()
  end

end
