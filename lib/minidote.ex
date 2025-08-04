defmodule Minidote do
  require Logger
  alias LinkLayer.StatusServer
  alias TestSupport.RelayGen
  def start_link() do
    Application.put_env(:minidote, :uuid_seed, UUID.uuid4())
    {:ok, _pid} = StatusServer.start_link()
    {:ok, _pid} = RelayGen.start_link()
    {:ok, _pid} = CrdtServer.start_link()
    {:ok, _pid} = Broadcasts.RCOB.start_link()
    {:ok, _pid} = Broadcasts.RB.start_link()
    {:ok, _pid} = Broadcasts.BEB.start_link()
    {:ok, _pid} = LinkLayer.LLGateway.start_link()
    {:ok, _pid} = TestSupport.ProcessMonitor.start_link()
    Logger.info("Started and linked Minidote... on node #{inspect(node())}")
    :ok
  end

  def start(parallel \\ false) do
    Application.put_env(:minidote, :uuid_seed, UUID.uuid4())
    fun = fn ->
      {:ok, _pid} = StatusServer.start()
      {:ok, _pid} = RelayGen.start()
      {:ok, _pid} = CrdtServer.start()
      {:ok, _pid} = Broadcasts.RCOB.start()
      {:ok, _pid} = Broadcasts.RB.start()
      {:ok, _pid} = Broadcasts.BEB.start()
      {:ok, _pid} = LinkLayer.LLGateway.start()
      {:ok, _pid} = TestSupport.ProcessMonitor.start()
      Logger.info("Started Minidote... on node #{inspect(node())}")
    end
    if (parallel) do
      spawn(fun)
    else
      fun.()
    end
    :ok
  end

  def stop() do
    :ok = RelayGen.stop()
    :ok = CrdtServer.stop()
    :ok = Broadcasts.RCOB.stop()
    :ok = Broadcasts.RB.stop()
    :ok = Broadcasts.BEB.stop()
    :ok = LinkLayer.LLGateway.stop()
    :ok = TestSupport.ProcessMonitor.stop()
    :ok = StatusServer.stop()
    Logger.info("Stopped Minidote on node #{inspect(node())}")
    :ok
  end


end
