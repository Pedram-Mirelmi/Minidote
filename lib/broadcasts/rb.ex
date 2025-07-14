defmodule Broadcasts.RB do
  alias Broadcasts.BEB
  use GenServer
  require Logger

  def start_link() do
    # Logger.info("started start_link on rb")
    rb_pname = Application.get_env(:minidote, :rb_pname)
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    res = GenServer.start_link(
      __MODULE__,
      %{
        subs: MapSet.new([{:gen, rcob_pname}]),
        delivered: MapSet.new()
      },
      name: rb_pname
    )
    # Logger.info("finished start_link on rb")
    res
  end

  def start() do
    # Logger.info("started start on rb")
    rb_pname = Application.get_env(:minidote, :rb_pname)
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    res = GenServer.start(
      __MODULE__,
      %{
        subs: MapSet.new([{:gen, rcob_pname}]),
        delivered: MapSet.new()
      },
      name: rb_pname
    )
    # Logger.info("finished start on rb")
    res
  end

  def stop() do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    try do
      GenServer.stop(rb_pname)
    catch
      :exit, _ ->
        Logger.warning("RB was already stopped or did not exist!")
    end
  end

  @impl true
  def init(init_arg) do
    # Logger.info("init\0 started on rb")
    {:ok, init_arg}
  end

  def subscribe({:gen, pid} = subscription) when is_pid(pid) do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    GenServer.cast(rb_pname, {:subscribe, subscription})
  end

  def subscribe({:fn, f} = subscription) when is_function(f) do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    GenServer.cast(rb_pname, {:subscribe, subscription})
  end

  def broadcast(m) do
    m_id = Utility.generate_unique_id()
    BEB.broadcast({m_id, m})
  end


  @impl true
  def handle_cast({:subscribe, subscription}, %{subs: subs} = state) do
    new_state = %{state | subs: MapSet.put(subs, subscription)}
    {:noreply, new_state}
  end

  @impl true
  @spec handle_cast({atom(), term(), {Utility.msg_id(), term()}}, map()) :: {atom(), map()}
  def handle_cast({:beb_deliver, from, {m_id, msg}}, %{delivered: delivered, subs: subs} = state) do
    # Logger.debug("rb_delivered msg #{inspect({m_id, msg})} from #{inspect(from)}")
    if not MapSet.member?(delivered, m_id) do
      new_state = %{state | delivered: MapSet.put(delivered, m_id)}
      rb_deliver(subs, from, msg)
      BEB.broadcast({m_id, msg})
      {:noreply, new_state}
    else
      {:noreply, state}
    end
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

  def rb_deliver(subs, from, msg) do
    Logger.debug("rb-delivering msg #{inspect(msg)}")
    for sub <- subs do
      case sub do
        {:gen, pid} ->
          GenServer.cast(pid, {:rb_deliver, from, msg})
        {:fn, f} ->
          f.(from, msg)
        other ->
          Logger.error("Invalid pattern of sub in the beb! #{inspect(other)}")
      end
    end
  end

end
