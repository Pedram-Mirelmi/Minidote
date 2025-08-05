defmodule Minidote.MinidoteSup do
  use Supervisor
  require Logger
  alias LinkLayer.StatusServer
  alias TestSupport.RelayGen

  def start_link() do
    Supervisor.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  def init(:ok) do
    children = [
      {StatusServer, []},
      {RelayGen, []},
      {CrdtServer, []},
      {Broadcasts.RCOB, []},
      {Broadcasts.RB, []},
      {Broadcasts.BEB, []},
      {LinkLayer.LLGateway, []},
      {TestSupport.ProcessMonitor, []}
    ]

    Supervisor.init(children, strategy: :one_for_all, name: __MODULE__)
  end

end
