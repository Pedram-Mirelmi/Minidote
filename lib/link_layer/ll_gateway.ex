defmodule LinkLayer.LLGateway do
  alias Broadcasts.BEB
  alias LinkLayer.StatusServer
  alias LinkLayer.LLGateway
  alias Utility.SubHandler
  require Logger
  use GenServer


  @moduledoc """
  The `LinkLayer.LLGateway` module is the bottom layer in the broadcast stack, responsible for
  node-to-node message delivery and dynamic cluster membership.

  Each node runs a `LLGateway` process that uses Erlang's process groups (`:pg`) for maintaining
  a cluster of connected nodes. It keeps a list of current members for immediate changes.
  On startup, a node attempts to discover and connect to an existing cluster by contacting
  any node in that cluster and initiating a **twin protocol** for state synchronization.

  ### Responsibilities:
  - Handles message broadcasting between nodes in the cluster.
  - Maintains the set of connected peer processes (`pg_members`).
  - Propagates a snapshot of its current node (via twin protocol) to newly joined nodes.
  - Forwards received messages to subscribed upper layers via `:ll_deliver` topic.

  ### Key Concepts:
  - **Twin protocol**: When a node joins, it calls an existing initialized node to fetch
    the entire application state. This ensures a consistent starting point for the new node.
    See the dynamic membership section in the README for more details.

    A whole node state (or snapshot) is recursively defined through the layers in this form:
    ```
    {:<layer>_state, <transferable_state>, <upper_layer_state>}
    ```
    where `<layer>` is the name of the layer (e.g., `ll`, `beb`, `rb`, etc.), and `<transferable_state>` is the state
    that can be transferred to a new node.
    The upper layer state is recursively defined in the same way, allowing for a full state transfer

  - **Cluster topology events** (`:join`, `:leave`) are published to a special topic
    (`:cluster_topology_topic`) for other components to react.

  ### Subscriptions:
  Modules can subscribe to `:ll_deliver` to receive incoming network messages,
  and to `:cluster_topology_topic` to track membership changes.

  See also: `LinkLayer.StatusServer`, `Utility.SubHandler`
"""


  @type from :: pid()

  @type ll_state :: %{sub_handler: SubHandler.t(), pg_members: MapSet.t(pid())}

  @type transferable_state :: %{pg_members: MapSet.t(pid())}

  @type upper_layer_state :: BEB.md_full_state()

  @type md_full_state ::
    {:ll_state, transferable_state(), upper_layer_state()}
    |
    {:ll_state, :empty, {:beb_state, :empty, {:rb_state, :empty, {:rcob_state, :empty, {:crdt_state, :empty}}}}}




    @spec start_link(any()) :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link(_) do
    start_link()
  end

  @spec start_link() :: :ignore | {:error, any()} | {:ok, pid()}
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

  @spec start() :: :ignore | {:error, any()} | {:ok, pid()}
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
  def stop(gracefull \\ true) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    try do
      if gracefull do
        GenServer.stop(ll_pname)
      else
        case Process.whereis(ll_pname) do
          pid when pid != nil ->
            Process.exit(pid, :kill)
            :ok
          nil ->
            :ok
        end
      end
    catch
      :exit, _ ->
        # Logger.warning("Gateway was already stopped or did not exist!")
        :ok
    end
  end

  @impl true
  @spec init(map()) :: {:ok, any()}
  def init(init_state) do
    # Logger.info("started function on node #{inspect(node())} with pid: #{inspect(self())}")
    new_sub_handler = do_initial_sub(%SubHandler{})
    # Logger.debug("on node #{node()} connected to nodes: #{inspect(Node.list())}")
    {:ok, minidote_full_state} = dynamically_join()
    my_new_state =
      case minidote_full_state do
        {:ll_state, ll_state, upper_layer_state} when ll_state != :empty ->
          beb_pname = Application.get_env(:minidote, :beb_pname)
          GenServer.cast(beb_pname, {:set_state, upper_layer_state})
          my_new_state = Map.put(ll_state, :sub_handler, new_sub_handler)
          my_new_state
        _other ->
          init_state |>
            Map.put(:pg_members, MapSet.new()) |>
            Map.put(:sub_handler, new_sub_handler)
      end
    # Logger.debug("on node #{inspect(self())}@#{node()} with members: #{inspect(:pg.get_members(group_name))} and nodes: #{inspect(Node.list())}")
    # Logger.debug("on node #{inspect(node())} process: #{inspect(self())} new state: #{inspect(my_new_state)}")

    {:ok, my_new_state}
  end


  @spec dynamically_join() :: {:ok, md_full_state()}
  defp dynamically_join() do
    group_name = Application.get_env(:minidote, :ll_pg_group)
    :pg.start(:global)
    :pg.monitor(:global, group_name)
    :ok = :pg.join(:global, group_name, self())

    # `connector@ip` is just a centric dummy node to connect main nodes in a cluster
    other_nodes = Node.list()
    |> Enum.reject(fn node -> to_string(node) |> String.starts_with?("connector@") end)
    other_twin = Enum.find(other_nodes, nil, fn node ->
      :rpc.call(node, StatusServer, :initiated?, [])
    end)
    minidote_full_state =
      if(other_twin == nil) do
        {:ll_state, :empty, {:beb_state, :empty, {:rb_state, :empty, {:rcob_state, :empty, {:crdt_state, :empty}}}}}
      else
        {:ok, state} = :rpc.call(other_twin, LLGateway, :be_my_twin_rpc, [self()], :infinity)
        state
      end
    # Logger.debug("here on node #{inspect(node())}, state: #{inspect(minidote_full_state)}")
    :ok = StatusServer.set_initiated(true)

    # Logger.debug("here!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!! on node #{inspect(node())}")
    {:ok, minidote_full_state}
  end

  @spec do_initial_sub(SubHandler.t()) :: SubHandler.t()
  defp do_initial_sub(%SubHandler{} = sub_handler) do # subscribe upper leyer to itself
    beb_pname = Application.get_env(:minidote, :beb_pname)

    sub_handler
      |> subscribe({:gen, beb_pname}, :ll_deliver)
      |> SubHandler.add_topic(:cluster_topology_topic)
  end

  @spec leave_cluster() :: any()
  def leave_cluster() do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    GenServer.call(ll_pname, {:leave_cluster})
  end

  @spec be_my_twin_rpc(pid()) :: {:ok, md_full_state()}
  def be_my_twin_rpc(new_ll_pid) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    :ok = wait_for_p(ll_pname)
    minidote_state = GenServer.call(ll_pname, {:be_my_twin, new_ll_pid}, :infinity)
    {:ok, minidote_state}
  end

  @spec broadcast(any()) :: :ok
  def broadcast(m) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)
    if(ll_pid == nil) do
      Logger.warning("LL process is not running, cannot broadcast!")
      raise "LL process on node #{inspect(node())} is not running, cannot broadcast! msg: #{inspect(m)}"
    end
    GenServer.cast(ll_pname, {:broadcast, m})
  end

  @spec subscribe(SubHandler.subscription(), SubHandler.topic()) :: :ok
  def subscribe(subscription, topic) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    GenServer.cast(ll_pname, {:subscribe, subscription, topic})
  end

  @spec subscribe(SubHandler.t(), SubHandler.subscription(), SubHandler.topic()) :: SubHandler.t()
  defp subscribe(sub_handler, subscription, topic) do
    SubHandler.add_subscription(sub_handler, subscription, topic)
  end

  @impl true
  def handle_cast({:broadcast, m}, state) do
    # Logger.debug("on node: #{inspect(node())} process: #{inspect(self())} in broadcast!!! state: #{inspect(state)}")
    members = Map.get(state, :pg_members, MapSet.new())
    for member <- members do
      # Logger.debug("casting to #{inspect(member)}")
      GenServer.cast(member, {:remote, {self(), m}})
    end
    {:noreply, state}
  end

  @impl true
  def handle_cast({:subscribe, subscription, topic}, %{sub_handler: %SubHandler{} = sub_handler} = state) do
    # Logger.debug("on node #{inspect(node())} received a subscription request: #{inspect(subscription)} for topic: #{inspect(topic)}")
    new_sub_handler = SubHandler.add_subscription(sub_handler, subscription, topic)
    {:noreply, %{state | sub_handler: new_sub_handler}}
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
  def handle_call({:be_my_twin, new_ll_pid}, _from, %{pg_members: %MapSet{} = members} = state) do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    upper_layer_state = GenServer.call(beb_pname, {:get_state})
    new_members = MapSet.put(members, new_ll_pid)
    to_send_state = {:ll_state, %{pg_members: new_members}, upper_layer_state}

    {:reply, to_send_state, %{state | pg_members: new_members}}
  end

  @impl true
  def handle_call({:leave_cluster}, _from, %{} = state) do
    # Logger.info("on node #{inspect(node())} LL Gateway is leaving cluster")
    :pg.leave(:global, Application.get_env(:minidote, :ll_pg_group), self())
    {:stop, :normal, :ok, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_info({_reference, :join, group, pids}, %{sub_handler: %SubHandler{} = sub_handler, pg_members: members} = state) do
    # Logger.debug("PID #{inspect(pid)} joined group #{inspect(group)}")
    SubHandler.publish(sub_handler, :cluster_topology_topic, {:join, group, pids})
    new_members = Enum.into(pids, members)
    new_state = %{state | pg_members: new_members}
    {:noreply, new_state}
  end

  @impl true
  def handle_info({_reference, :leave, group, pids}, %{sub_handler: %SubHandler{} = sub_handler, pg_members: members} = state) do
    # Logger.debug("PID #{inspect(pid)} left group #{inspect(group)}")
    SubHandler.publish(sub_handler, :cluster_topology_topic, {:leave, group, pids})
    new_members = Enum.reduce(pids, members, fn pid, acc -> MapSet.delete(acc, pid) end)
    new_state = %{state | pg_members: new_members}
    {:noreply, new_state}
  end

  @spec ll_deliver(SubHandler.t(), {any(), any()}
        ) :: :ok
  defp ll_deliver(%SubHandler{} = sub_handler, msg) do
    SubHandler.publish(sub_handler, :ll_deliver, msg)
  end

  @spec wait_for_p(atom() | pid(), integer()) :: :ok
  defp wait_for_p(pname, waiting_time \\ 50) do
    # Logger.debug("on node #{inspect(node())} waiting for pname: #{inspect(pname)}")
    Process.sleep(waiting_time)
    if Process.whereis(pname) == nil do
      wait_for_p(pname, waiting_time + waiting_time)
    else
      :ok
    end
  end
end
