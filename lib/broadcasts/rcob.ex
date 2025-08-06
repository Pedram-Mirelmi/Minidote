defmodule Broadcasts.RCOB do
  alias LinkLayer.LLGateway
  alias Broadcasts.RB
  alias Utility.SubHandler
  alias Utility.VectorClock
  use GenServer
  require Logger

  @moduledoc """
  The `Broadcasts.RCOB` module implements the **Reliable Causal Order Broadcast (RCOB)**
  layer of Minidote’s broadcast stack. It extends `RB` by ensuring that all delivered messages
  respect the **causal order** across replicas.

  This is the top-most layer of the broadcast system and provides the guarantees required for
  causally consistent CRDT operations.

  ### Responsibilities:
  - Ensures messages are delivered **only when causally ready** using vector clocks.
  - Buffers out-of-order messages in a `pendings` set until dependencies are met.
  - Delivers causally-ready messages to the CrdtServer layer via the `:rcob_deliver` topic.
  - Increments the local vector clock upon broadcast or delivery.

  ### Characteristics:
  - **Causal delivery**: Messages are only delivered once all causally prior messages
    (according to vector clocks) have been received.
  - **Self-delivery optimization**: Messages are delivered to self immediately, without delay.
  - **Pending queue processing**: Maintains a queue of blocked messages and checks them
    one by one and then processes if ready.

  ### Cluster Integration:
  - Subscribes to `:rb_deliver` topic from the lower RB layer.
  - During the twin protocol, on the old node, appends it own state to the full-state snapshot
    (`:get_state`) and on the new node, grabs its own state and pass it to the upper layers
  - Tracks vector clocks and pending messages per sender using `VectorClock`.

  See also: `Broadcasts.RB`, `CrdtServer`, `Utility.VectorClock`, `Utility.SubHandler`
  """


  @type from :: LLGateway.from()

  @type pending_msg :: {from(), VectorClock.t(), term()}

  @type rcob_state :: %{
    sub_handler: SubHandler.t(),
    pendings: MapSet.t(pending_msg()),
    vc: VectorClock.t()
  }

  @type transferable_state :: %{pendings: MapSet.t(pending_msg()), vc: VectorClock.t()}

  @type upper_layer_state :: CrdtServer.md_full_state()

  @type md_full_state :: {:rcob_state, transferable_state(), upper_layer_state()}


  @spec start_link(any()) :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link(_) do
    start_link()
  end


  @spec start_link() :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link() do
    # Logger.info("started start_link on rcob")
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    res = GenServer.start_link(
      __MODULE__,
      %{
        sub_handler: SubHandler.new(),
        pendings: MapSet.new(),
        vc: VectorClock.new()
      },
      name: rcob_pname
    )
    # Logger.info("finished start_link on rcob")
    res
  end

  @spec start() :: :ignore | {:error, any()} | {:ok, pid()}
  def start() do
    # Logger.info("started start on rcob")
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    res = GenServer.start(
      __MODULE__,
      %{
        sub_handler: SubHandler.new(),
        pendings: MapSet.new(),
        vc: VectorClock.new()
      },
      name: rcob_pname
    )
    # Logger.info("finished start on rcob")
    res
  end

  @spec stop(any()) :: :ok
  def stop(gracefull \\ true) do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    try do
      if gracefull do
        GenServer.stop(rcob_pname)
      else
        case Process.whereis(rcob_pname) do
          pid when pid != nil ->
            Process.exit(pid, :kill)
            :ok
          nil ->
            :ok
        end
      end
    catch
      :exit, _ ->
        # Logger.warning("RCOB was already stopped or did not exist!")
        :ok
    end
  end

  @impl true
  @spec init(rcob_state()) :: {:ok, rcob_state()}
  def init(%{vc: %VectorClock{} = vc, sub_handler: %SubHandler{} = sub_handler} = init_state) do
    # ll_pname = Application.get_env(:minidote, :ll_pname)
    # ll_pid = Process.whereis(ll_pname)
    new_sub_handler = do_initial_sub(sub_handler)
    # Logger.info("init\0 started on rcob")
    {:ok, %{init_state | vc: vc, sub_handler: new_sub_handler}}
  end

  @spec do_initial_sub(SubHandler.t()) :: SubHandler.t()
  defp do_initial_sub(%SubHandler{} = sub_handler) do
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    sub_handler |> subscribe({:gen, crdt_pname}, :rcob_deliver)
  end

  @spec subscribe(SubHandler.t(), SubHandler.subscription(), SubHandler.topic()) :: SubHandler.t()
  defp subscribe(sub_handler, subscription, topic) do
    SubHandler.add_subscription(sub_handler, subscription, topic)
  end

  @spec subscribe(SubHandler.subscription(), SubHandler.topic()) :: :ok
  def subscribe(subscription, topic) do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    GenServer.cast(rcob_pname, {:subscribe, subscription, topic})
  end

  @spec broadcast(any()) :: :ok
  def broadcast(m) do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    GenServer.cast(rcob_pname, {:broadcast, m})
    # rcob-deliver self process first:
  end


  @spec leave_cluster() :: any()
  def leave_cluster() do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    GenServer.call(rcob_pname, {:leave_cluster})
  end

  @impl true
  def handle_cast(
      {:subscribe, subscription, topic},
      %{
        sub_handler: %SubHandler{} = sub_handler,
      } = state
  ) do
    new_state = %{state | sub_handler: SubHandler.add_subscription(sub_handler, subscription, topic)}
    # Logger.debug("here in #{inspect(node())}, state: #{inspect(new_state.sub_handler)}")
    {:noreply, new_state}
  end

  @impl true
  def handle_cast(
    {:broadcast, m},
    %{
      sub_handler: %SubHandler{} = sub_handler,
      vc: %VectorClock{} = vc
    } = state
  ) do
    # Logger.debug("rcob-broadcasting msg #{inspect(m)}")
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)
    if(ll_pid == nil) do
      raise "LL process on node #{inspect(node())} is not running, cannot broadcast! msg: #{inspect(m)}"
    end
    rcob_deliver(sub_handler, ll_pid, m)
    RB.broadcast({ll_pid, vc, m})
    new_vc = VectorClock.increment(vc, ll_pid)
    new_state = %{state | vc: new_vc}
    {:noreply, new_state}
  end

  # a = {:rb_deliver, {#PID<0.222.0>, {%Utility.VectorClock{v: %{#PID<0.222.0> => 0}}, "This is the test msg"}}}
  def handle_cast(
      {:rb_deliver,
       {_rb_from, {from, msg_vc, msg}}},
      %{
        sub_handler: %SubHandler{} = sub_handler,
        pendings: pendings,
        vc: %VectorClock{} = vc
      } = state
  ) do
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)
    if from != ll_pid do
      new_pendings = MapSet.put(pendings, {from, msg_vc, msg})
      {new_pendings, new_vc} = do_the_while_loop(new_pendings, vc, sub_handler)
      {:noreply, %{state | pendings: new_pendings, vc: new_vc}}
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:rb_deliver, _msg}, state) do
    # This is a test msg from rb testing; should not happen in production
    # but happens in rb testing
    {:noreply, state}
  end

  @impl true
  def handle_cast({:set_state, {:rb_state, %{pendings: pendings, vc: vc}, upper_layer_state}}, state) do
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    GenServer.cast(crdt_pname, {:set_state, upper_layer_state})
    {:noreply, %{state | pendings: pendings, vc: vc}}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_call({:get_state}, _from, %{pendings: pendings, vc: vc} = state) do
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    upper_layer_state = GenServer.call(crdt_pname, {:get_state}, :infinity)

    {:reply, {:rb_state, %{pendings: pendings, vc: vc}, upper_layer_state}, state}
  end

  @impl true
  def handle_call({:leave_cluster}, _from, state) do
    # Logger.info("on node #{inspect(node())} RCOB is leaving cluster")
    RB.leave_cluster()
    {:stop, :normal, :ok, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end


  @spec do_the_while_loop(MapSet.t(pending_msg()), VectorClock.t(), SubHandler.t()) :: {MapSet.t(pending_msg()), VectorClock.t()}
  defp do_the_while_loop(pendings, %VectorClock{} = vc, %SubHandler{} = sub_handler) do
    ready_to_deliver =
      Enum.find(pendings, fn {_msg_from, msg_vc, _msg} ->
        VectorClock.leq(msg_vc, vc)
      end)
    case ready_to_deliver do
      {msg_from, _msg_vc, msg} ->
        new_pendings = MapSet.delete(pendings, ready_to_deliver)
        rcob_deliver(sub_handler, msg_from, msg)
        new_vc = VectorClock.increment(vc, msg_from)
        do_the_while_loop(new_pendings, new_vc, sub_handler)
      nil ->
        {pendings, vc}
    end
  end

  @spec rcob_deliver(SubHandler.t(), from(), term()) :: :ok
  defp rcob_deliver(sub_handler, from, msg) do
    # Logger.debug("on node: #{inspect(node())} rcob-delivering msg #{inspect(msg)} from #{inspect(from)}")
    SubHandler.publish(sub_handler, :rcob_deliver, {from, msg})
  end

end
