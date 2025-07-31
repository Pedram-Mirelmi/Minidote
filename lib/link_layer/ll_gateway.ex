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
    # Logger.info("finished function")
  end

  @spec stop() :: :ok
  def stop() do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    try do
      GenServer.stop(ll_pname)
    catch
      :exit, _ ->
        # Logger.warning("Gateway was already stopped or did not exist!")
        :ok
    end
  end

  @impl true
  @spec init(any()) :: {:ok, any()}
  def init(%{sub_handler: %SubHandler{} = sub_handler} = init_state) do
    # Logger.info("started function on node #{inspect(node())} with pid: #{inspect(self())}")
    new_sub_handler = do_initial_sub(sub_handler)
    group_name = Application.get_env(:minidote, :ll_pg_group)
    # Logger.debug("on node #{node()} connected to nodes: #{inspect(Node.list())}")
    :pg.start_link()
    :pg.monitor(group_name)
    :pg.join(group_name, self())
    # Logger.debug("on node #{inspect(self())}@#{node()} with members: #{inspect(:pg.get_members(group_name))} and nodes: #{inspect(Node.list())}")

    {:ok, %{init_state | sub_handler: new_sub_handler}}
  end

  defp do_initial_sub(%SubHandler{} = sub_handler) do # subscribe upper leyer to itself
    beb_pname = Application.get_env(:minidote, :beb_pname)
    rcob_pname = Application.get_env(:minidote, :rcob_pname)

    sub_handler
      |> subscribe({:gen, beb_pname}, :ll_deliver)
      |> subscribe({:gen, rcob_pname}, :cluster_topology_topic)
  end

  @spec broadcast(any()) :: list()
  def broadcast(m) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)
    if(ll_pid === nil) do
      Logger.warning("LL process is not running, cannot broadcast!")
      raise "LL process on node #{inspect(node())} is not running, cannot broadcast! msg: #{inspect(m)}"
    end

    group_name = Application.get_env(:minidote, :ll_pg_group)
    members = :pg.get_members(group_name)
    for member <- members do
      # Logger.debug("casting to #{inspect(member)}")
      GenServer.cast(member, {:remote, {ll_pid, m}})
    end
    # Logger.debug("here")
  end

  @spec subscribe(SubHandler.subscription(), any()) :: :ok
  def subscribe(subscription, topic) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    GenServer.cast(ll_pname, {:subscribe, subscription, topic})
  end

  defp subscribe(sub_handler, subscription, topic) do
    SubHandler.add_subscription(sub_handler, subscription, topic)
  end

  @impl true
  def handle_cast({:subscribe, subscription, topic}, %{sub_handler: %SubHandler{} = sub_handler}) do
    # Logger.debug("on node #{inspect(node())} received a subscription request: #{inspect(subscription)} for topic: #{inspect(topic)}")
    new_state = %{sub_handler: SubHandler.add_subscription(sub_handler, subscription, topic)}
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:remote, {from, msg}}, %{sub_handler: %SubHandler{} = sub_handler} = state) do
    # Logger.info("on node #{inspect(node())} received a remote msg: #{inspect(msg)} from #{inspect(from)}")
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
  def handle_info({_reference, :join, group, pids}, %{sub_handler: %SubHandler{} = sub_handler} = state) do
    # Logger.debug("PID #{inspect(pid)} joined group #{inspect(group)}")
    SubHandler.publish(sub_handler, :cluster_topology_topic, {:join, group, pids})
    {:noreply, state}
  end

  @impl true
  def handle_info({_reference, :leave, group, pids}, %{sub_handler: %SubHandler{} = sub_handler} = state) do
    SubHandler.publish(sub_handler, :cluster_topology_topic, {:leave, group, pids})
    # Logger.debug("PID #{inspect(pid)} left group #{inspect(group)}")
    {:noreply, state}
  end

  @spec ll_deliver(
          %Utility.SubHandler{:topics_subs => map()},
          {any(), any()}
        ) :: :ok
  defp ll_deliver(%SubHandler{} = sub_handler, msg) do
    SubHandler.publish(sub_handler, :ll_deliver, msg)
  end
end
