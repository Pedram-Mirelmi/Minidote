defmodule LinkLayer.LLGateway do
  require Logger
  use GenServer

  def start_link() do
    # Logger.info("started function")
    ll_pname = Application.get_env(:minidote, :ll_pname)
    beb_pname = Application.get_env(:minidote, :beb_pname)
    GenServer.start_link(__MODULE__, %{subs: MapSet.new([{:gen, beb_pname}])}, name: ll_pname)
    # Logger.info("finished function")
  end

  def start() do
    # Logger.info("started function")
    ll_pname = Application.get_env(:minidote, :ll_pname)
    beb_pname = Application.get_env(:minidote, :beb_pname)
    GenServer.start(__MODULE__, %{subs: MapSet.new([{:gen, beb_pname}])}, name: ll_pname)
    # Logger.info("finished function")
  end

  def stop() do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    try do
      GenServer.stop(ll_pname)
    catch
      :exit, _ ->
        Logger.warning("Gateway was already stopped or did not exist!")
    end
  end

  @impl true
  def init(init_arg) do
    # Logger.info("started function on node #{inspect(node())} with pid: #{inspect(self())}")
    group_name = Application.get_env(:minidote, :ll_group)
    # Logger.debug("on node #{node()} connected to nodes: #{inspect(Node.list())}")
    :pg.start_link()
    :pg.join(group_name, self())
    # Logger.debug("on node #{inspect(self())}@#{node()} with members: #{inspect(:pg.get_members(group_name))}")

    {:ok, init_arg}
  end

  def broadcast(m) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)

    group_name = Application.get_env(:minidote, :ll_group)
    members = :pg.get_members(group_name)
    for member <- members do
      # Logger.debug("casting to #{inspect(member)}")
      GenServer.cast(member, {:remote, ll_pid, m})
    end
    # Logger.debug("here")
  end

  def subscribe(subscription) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    GenServer.cast(ll_pname, {:subscribe, subscription})
  end

  @impl true
  def handle_cast({:subscribe, subscription}, %{subs: subs} = state) do
    new_state = %{state | subs: MapSet.put(subs, subscription)}
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:remote, from, msg}, %{subs: subs} = state) do
    # Logger.info("on node #{inspect(node())} received a remote msg: #{inspect(msg)} from #{inspect(from)}")
    for sub <- subs do
      case sub do
        {:gen, pid} ->
          GenServer.cast(pid, {:ll_deliver, from, msg})
          # Logger.debug("casted to gen subscriber #{inspect(pid)}")
          # Logger.debug("alive: #{inspect(Process.alive?(Process.whereis(pid)))}")
        {:fn, f} -> f.(from, msg)
      end
    end
    {:noreply, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, on node #{inspect(node())} when state=#{inspect(state)}")
    {:noreply, state}
  end

end
