defmodule CrdtServer do
  alias CrdtServer.State
  use GenServer
  require Logger

  def start_link() do
    # Logger.info("started start_link on crdt_server")
    pname = Application.get_env(:minidote, :crdt_pname)
    res = GenServer.start_link(__MODULE__, %State{}, name: pname)
    # Logger.info("finished start_link on crdt_server")
    res
  end

  def start() do
    # Logger.info("started start on crdt_server")
    pname = Application.get_env(:minidote, :crdt_pname)
    res = GenServer.start(__MODULE__, %State{}, name: pname)
    # Logger.info("finished start on crdt_server")
    res
  end

    def stop() do
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    try do
      GenServer.stop(crdt_pname)
    catch
      :exit, _ ->
        Logger.warning("CRDT server was already stopped or did not exist!")
    end
  end

  @impl true
  def init(init_arg) do
    # Logger.info("started init on crdt_server")
    {:ok, init_arg}
  end


    @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
  end


end
