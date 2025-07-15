defmodule Minidote do
  def start_link(ll \\ false, beb \\ false, rb \\ false, rcob \\ false, crdt \\ false) do
    if crdt do
      CrdtServer.start_link()
    end
    if rcob do
      Broadcasts.RCOB.start_link()
    end
    if rb do
      Broadcasts.RB.start_link()
    end
    if beb do
      Broadcasts.BEB.start_link()
    end
    if ll do
      LinkLayer.LLGateway.start_link()
    end
  end

  def start(ll \\ false, beb \\ false, rb \\ false, rcob \\ false, crdt \\ false) do
    if crdt do
      CrdtServer.start()
    end
    if rcob do
      Broadcasts.RCOB.start()
    end
    if rb do
      Broadcasts.RB.start()
    end
    if beb do
      Broadcasts.BEB.start()
    end
    if ll do
      LinkLayer.LLGateway.start()
    end
  end

  def stop(ll \\ false, beb \\ false, rb \\ false, rcob \\ false, crdt \\ false) do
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
  end


end
