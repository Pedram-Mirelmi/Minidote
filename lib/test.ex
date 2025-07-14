defmodule Minidote.Test do
  require Logger
  def test1() do
    pid = spawn_link(fn -> Process.sleep(10000000000) end)
  end

  def test2() do
    pid = Process.whereis(:beb_p)
    # Logger.debug("#{inspect(pid)}")
    # Logger.debug("#{inspect(Process.alive?(pid))}")
  end

end
