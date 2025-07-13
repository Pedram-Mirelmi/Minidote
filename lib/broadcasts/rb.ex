defmodule Broadcasts.RB do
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

  @impl true
  def init(init_arg) do
    # Logger.info("init\0 started on rb")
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
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
    {:noreply, state}
  end


end
