defmodule Minidote.MinidoteSup do
  use Supervisor
  require Logger
  alias TestSupport.ProcessMonitor
  alias LinkLayer.LLGateway
  alias Broadcasts.BEB
  alias Broadcasts.RB
  alias Broadcasts.RCOB
  alias LinkLayer.StatusServer
  alias TestSupport.RelayGen

  @moduledoc """
  The `Minidote.MinidoteSup` module is the main supervisor for the Minidote application.
  It starts all the core components of the system from top to bottom layers.
  """

  def start_link() do
    Supervisor.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  def init(:ok) do
    children = [
      {StatusServer, []},
      {RelayGen, []},
      {CrdtServer, []},
      {RCOB, []},
      {RB, []},
      {BEB, []},
      {LLGateway, []},
      {ProcessMonitor, []}
    ]

    Supervisor.init(children, strategy: :one_for_all)
  end

end
