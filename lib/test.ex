defmodule Minidote.Test do
  require Logger
  def test1() do
    spawn_link(fn -> Process.sleep(10000000000) end)
  end

  def test2() do
    Process.whereis(:beb_p)
    # Logger.debug("#{inspect(pid)}")
    # Logger.debug("#{inspect(Process.alive?(pid))}")
  end

end
