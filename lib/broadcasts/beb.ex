defmodule Broadcasts.BEB do
  alias IEx.App
  alias LinkLayer.LLGateway
  use GenServer
  require Logger

  def start_link() do
    # Logger.info("start_link started on beb")
    beb_pname = Application.get_env(:minidote, :beb_pname)
    rb_pname = Application.get_env(:minidote, :rb_pname)
    res = GenServer.start_link(__MODULE__, %{subs: MapSet.new([{:gen, rb_pname}])}, name: beb_pname)
    # Logger.info("finished start_link on beb")
    res
  end

  def start() do
    # Logger.info("start started on beb")
    beb_pname = Application.get_env(:minidote, :beb_pname)
    rb_pname = Application.get_env(:minidote, :rb_pname)
    res = GenServer.start(__MODULE__, %{subs: MapSet.new([{:gen, rb_pname}])}, name: beb_pname)
    # Logger.info("finished start on beb")
    res
  end

  def stop() do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    try do
      GenServer.stop(beb_pname)
    catch
      :exit, _ ->
        Logger.warning("BEB was already stopped or did not exist!")
    end
  end

  @impl true
  def init(init_arg) do
    # Logger.info("init\0 started on beb")
    {:ok, init_arg}
  end

  def broadcast(m) do
    # this node always identifies with its ll_pname pid
    pname = Application.get_env(:minidote, :ll_pname)
    pid = Process.whereis(pname)
    LLGateway.broadcast(m)
  end

  def beb_deliver(subs, from, msg) do
    # Logger.debug("beb-delivering msg #{inspect(msg)}")
    for sub <- subs do
      case sub do
        {:gen, pid} ->
          GenServer.cast(pid, {:beb_deliver, from, msg})
        {:fn, f} ->
          f.(from, msg)
        other ->
          Logger.error("Invalid pattern of sub in the beb! #{inspect(other)}")
      end
    end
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
  def handle_cast({:ll_deliver, from, msg}, %{subs: subs} = state) do
    # Logger.info("beb-delivered msg #{inspect(msg)} from #{inspect(from)}")
    beb_deliver(subs, from, msg)
    {:noreply, state}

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
