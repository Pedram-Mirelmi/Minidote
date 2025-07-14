defmodule Broadcasts.RCOB do
  alias Utility.VectorClock
  use GenServer
  require Logger

  def start_link() do
    # Logger.info("started start_link on rcob")
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    res = GenServer.start_link(
      __MODULE__,
      %{
        subs: MapSet.new([:gen, crdt_pname]),
        pendings: MapSet.new(),
        vc: VectorClock.new()
      },
      name: rcob_pname
    )
    # Logger.info("finished start_link on rcob")
    res
  end

  def start() do
    # Logger.info("started start on rcob")
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    res = GenServer.start(
      __MODULE__,
      %{
        subs: MapSet.new([:gen, crdt_pname]),
        pendings: MapSet.new(),
        vc: VectorClock.new()
      },
      name: rcob_pname
    )
    # Logger.info("finished start on rcob")
    res
  end

    def stop() do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    try do
      GenServer.stop(rcob_pname)
    catch
      :exit, _ ->
        Logger.warning("RCOB was already stopped or did not exist!")
    end
  end


  @impl true
  def init(init_arg) do
    # Logger.info("init\0 started on rcob")
    {:ok, init_arg}
  end

   def subscribe({:gen, pid} = subscription) when is_pid(pid) do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    GenServer.cast(beb_pname, {:subscribe, subscription})
  end

  def subscribe({:fn, f} = subscription) when is_function(f) do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    GenServer.cast(beb_pname, {:subscribe, subscription})
  end

  @impl true
  def handle_cast({:subscribe, subscription}, %{subs: subs} = state) do
    new_state = %{state | subs: MapSet.put(subs, subscription)}
    {:noreply, new_state}
  end


  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end



end
