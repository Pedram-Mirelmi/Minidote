defmodule LinkLayer.LLGateway do
  alias Utility.SubHandler
  require Logger
  use GenServer

  def start_link() do
    # Logger.info("started function")
    ll_pname = Application.get_env(:minidote, :ll_pname)
    GenServer.start_link(__MODULE__,
      %{
        sub_handler: SubHandler.new(),
      },
      name: ll_pname
    )
    do_initial_sub()
    # Logger.info("finished function")
  end

  def start() do
    # Logger.info("started function")
    ll_pname = Application.get_env(:minidote, :ll_pname)
    GenServer.start(__MODULE__,
      %{
        sub_handler: SubHandler.new(),
      },
      name: ll_pname
    )
    do_initial_sub()
    # Logger.info("finished function")
  end

  defp do_initial_sub() do # subscribe upper leyer to itself
    beb_pname = Application.get_env(:minidote, :beb_pname)
    subscribe({:gen, beb_pname}, :ll_deliver)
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
    :pg.monitor(group_name)
    :pg.join(group_name, self())
    # Logger.debug("on node #{inspect(self())}@#{node()} with members: #{inspect(:pg.get_members(group_name))} and nodes: #{inspect(Node.list())}")

    {:ok, init_arg}
  end

  def broadcast(m) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)

    group_name = Application.get_env(:minidote, :ll_group)
    members = :pg.get_members(group_name)
    for member <- members do
      # Logger.debug("here in #{inspect(node())}, members: #{inspect(members)}")

      # Logger.debug("casting to #{inspect(member)}")
      GenServer.cast(member, {:remote, {ll_pid, m}})
    end
    # Logger.debug("here")
  end

  def subscribe(subscription, topic) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    GenServer.cast(ll_pname, {:subscribe, subscription, topic})
  end

  @impl true
  def handle_cast({:subscribe, subscription, topic}, %{sub_handler: %SubHandler{} = sub_handler}) do
    new_state = %{sub_handler: SubHandler.add_subscription(sub_handler, subscription, topic)}
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:remote, {from, msg}}, %{sub_handler: %SubHandler{} = sub_handler} = state) do
    Logger.info("on node #{inspect(node())} received a remote msg: #{inspect(msg)} from #{inspect(from)}")
    # trigger receive
    ll_deliver(sub_handler, {from, msg})
    {:noreply, state}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, on node #{inspect(node())} when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_info({reference, :join, group, pid}, state) do
    Logger.debug("PID #{inspect(pid)} joined group #{inspect(group)}")
    {:noreply, state}
  end

  @impl true
  def handle_info({reference, :leave, group, pid}, state) do
    Logger.debug("PID #{inspect(pid)} left group #{inspect(group)}")
    {:noreply, state}
  end

  def ll_deliver(%SubHandler{} = sub_handler, {from, msg}) do
    SubHandler.publish(sub_handler, :ll_deliver, {from, msg})
    # for sub <- subs do
    #   case sub do
    #     {:gen, pid} ->
    #       GenServer.cast(pid, {:ll_deliver, from, msg})
    #       # Logger.debug("casted to gen subscriber #{inspect(pid)}")
    #       # Logger.debug("alive: #{inspect(Process.alive?(Process.whereis(pid)))}")
    #     {:fn, f} -> f.(from, msg)
    #   end
    # end
  end
end
