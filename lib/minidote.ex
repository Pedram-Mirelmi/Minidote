defmodule Minidote do
  require Logger
  alias TestSupport.RelayGen
  def start_link(opts \\ []) do
    ll = Keyword.get(opts, :ll, false)
    beb = Keyword.get(opts, :beb, false)
    rb = Keyword.get(opts, :rb, false)
    rcob = Keyword.get(opts, :rcob, false)
    crdt = Keyword.get(opts, :crdt, false)

    Logger.info("Starting Minidote... on node #{inspect(node())}")

    {:ok, _pid} = RelayGen.start_link()

    if crdt do
      {:ok, _pid} = CrdtServer.start_link()
    end
    if rcob do
      {:ok, _pid} = Broadcasts.RCOB.start_link()
    end
    if rb do
      {:ok, _pid} = Broadcasts.RB.start_link()
    end
    if beb do
      {:ok, _pid} = Broadcasts.BEB.start_link()
    end
    if ll do
      {:ok, _pid} = LinkLayer.LLGateway.start_link()
    end
    {:ok, _pid} = TestSupport.ProcessMonitor.start_link(opts)
    :ok
  end

  def start(opts \\ []) do
    ll = Keyword.get(opts, :ll, false)
    beb = Keyword.get(opts, :beb, false)
    rb = Keyword.get(opts, :rb, false)
    rcob = Keyword.get(opts, :rcob, false)
    crdt = Keyword.get(opts, :crdt, false)
    Logger.info("Starting Minidote... on node #{inspect(node())}")

    {:ok, _pid} = RelayGen.start()

    if crdt do
      {:ok, _pid} = CrdtServer.start()
    end
    if rcob do
      {:ok, _pid} = Broadcasts.RCOB.start()
    end
    if rb do
      {:ok, _pid} = Broadcasts.RB.start()
    end
    if beb do
      {:ok, _pid} = Broadcasts.BEB.start()
    end
    if ll do
      {:ok, _pid} = LinkLayer.LLGateway.start()
    end
    {:ok, _pid} = TestSupport.ProcessMonitor.start(opts)
    :ok
  end

  def stop(opts \\ []) do
    ll = Keyword.get(opts, :ll, true)
    beb = Keyword.get(opts, :beb, true)
    rb = Keyword.get(opts, :rb, true)
    rcob = Keyword.get(opts, :rcob, true)
    crdt = Keyword.get(opts,:crdt, true)

    Logger.info("Stopping Minidote... on node #{inspect(node())}")

    TestSupport.ProcessMonitor.stop()
    if ll do
      LinkLayer.LLGateway.stop()
    end
    if beb do
      Broadcasts.BEB.stop()
    end
    if rb do
      Broadcasts.RB.stop()
    end
    if rcob do
      Broadcasts.RCOB.stop()
    end
    if crdt do
      CrdtServer.stop()
    end

    RelayGen.stop()

    :ok
  end


end
