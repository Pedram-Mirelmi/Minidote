defmodule Broadcasts.BEB do
  alias Broadcasts.RB
  alias Utility.SubHandler
  alias LinkLayer.LLGateway
  alias Utility.SubHandler
  use GenServer
  require Logger

  @moduledoc """
  The `Broadcasts.BEB` module implements the **Best-Effort Broadcast (BEB)** layer
  in the Minidote broadcast stack.

  This is the bottom layer of the broadcast abstraction stack, responsible for
  sending messages to all nodes in the cluster without providing reliability
  guarantees on its own.

  ### Responsibilities:
  - Forwards messages to all connected nodes via the Link Layer (`LLGateway`).
  - Delivers received messages to subscribed upper layers via the `:beb_deliver` topic.
  - Handles propagation of full state (`md_full_state`) during the twin protocol for dynamic membership.

  ### Characteristics:
  - **Unreliable delivery**: BEB does not deduplicate messages nor detect losses.
    Higher layers (like RB and RCOB) build on top of BEB to add such guarantees.
  - **Stateless**: It does not track delivered messages or acknowledgements.
  - **Subscription-based**: Uses the internal `SubHandler` system to notify upper layers (e.g., RB).

  ### Cluster Integration:
  - Subscribes to messages from `LLGateway` via `:ll_deliver` topic.
  - During the twin protocol, on the old node, appends it own state (which is :nothing!) to the full-state snapshot
    (`:get_state`) and on the new node, grabs its own state and pass it to the upper layers

  See also: `Broadcasts.RB`, `LinkLayer.LLGateway`, `Utility.SubHandler`
  """


  @type from :: LLGateway.from()

  @type beb_state :: %{sub_handler: SubHandler.t()}

  @type transferable_state :: :nothing

  @type upper_layer_state :: RB.md_full_state()

  @type md_full_state :: {:beb_state, transferable_state(), upper_layer_state()}



  @spec start_link(any()) :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link(_) do
    start_link()
  end


  @spec start_link() :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link() do
    # Logger.info("start_link started on beb")
    beb_pname = Application.get_env(:minidote, :beb_pname)
    res = GenServer.start_link(__MODULE__,
      %{
        sub_handler: SubHandler.new()
      },
      name: beb_pname
    )
    # Logger.info("finished start_link on beb")
    res
  end

  @spec start() :: :ignore | {:error, any()} | {:ok, pid()}
  def start() do
    # Logger.info("start started on beb")
    beb_pname = Application.get_env(:minidote, :beb_pname)
    res = GenServer.start(__MODULE__,
      %{
        sub_handler: SubHandler.new()
      },
      name: beb_pname
    )

    # Logger.info("finished start on beb")
    res
  end


  @spec stop(boolean()) :: :ok
  def stop(gracefull \\ true) do
    # Logger.debug("on node #{inspect(node())} Stopping BEB")
    beb_pname = Application.get_env(:minidote, :beb_pname)
    try do
      if gracefull do
        GenServer.stop(beb_pname)
      else
        case Process.whereis(beb_pname) do
          pid when pid != nil ->
            Process.exit(pid, :kill)
            :ok
          nil ->
            :ok
        end
      end
    catch
      :exit, _ ->
        # Logger.warning("BEB was already stopped or did not exist!")
        :ok
    end
  end

  @impl true
  @spec init(beb_state()) ::
          {:ok, beb_state()}
  def init(%{sub_handler: %SubHandler{} = sub_handler} = init_state) do
    # Logger.debug("init\0 started on beb on node: #{inspect(node())}")
    new_sub_handler = do_initial_sub(sub_handler)

    {:ok, %{init_state | sub_handler: new_sub_handler}}
  end

  @spec do_initial_sub(SubHandler.t()) :: SubHandler.t()
  defp do_initial_sub(%SubHandler{} = sub_handler) do # subscribe upper leyer to itself
    rb_pname = Application.get_env(:minidote, :rb_pname)
    sub_handler |> subscribe({:gen, rb_pname}, :beb_deliver)
  end

  @spec leave_cluster() :: any()
  def leave_cluster() do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    GenServer.call(beb_pname, {:leave_cluster})
  end

  @spec broadcast(any()) :: :ok
  def broadcast(m) do
    # this node always identifies with its ll_pname pid
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)
    LLGateway.broadcast({ll_pid, m})
  end

  @spec subscribe(SubHandler.subscription(), SubHandler.topic()) :: :ok
  def subscribe(subscription, topic) do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    GenServer.cast(beb_pname, {:subscribe, subscription, topic})
  end

  @spec subscribe(SubHandler.t(), SubHandler.subscription(), SubHandler.topic()) :: SubHandler.t()
  defp subscribe(sub_handler, subscription, topic) do
    SubHandler.add_subscription(sub_handler, subscription, topic)
  end

  @impl true
  def handle_cast({:subscribe, subscription, topic}, %{sub_handler: %SubHandler{} = sub_handler}) do
    new_state = %{sub_handler: SubHandler.add_subscription(sub_handler, subscription, topic)}
    # Logger.debug("here in #{inspect(node())}, state: #{inspect(new_state.sub_handler)}")
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:ll_deliver, {_ll_from, {from, msg}}},  %{sub_handler: %SubHandler{} = sub_handler} = state) do
    # Logger.info("beb-delivered msg #{inspect(msg)} from #{inspect(from)}")
    # trigger beb-deliver
    beb_deliver(sub_handler, {from, msg})
    {:noreply, state}
  end

  @impl true
  def handle_cast({:ll_deliver, _msg}, state) do
    # This is a test msg from ll testing; should not happen in production
    # but happens in ll testing
    {:noreply, state}
  end

  @impl true
  def handle_cast({:set_state, {:beb_state, :nothing, upper_layer_state}}, state) do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    GenServer.cast(rb_pname, {:set_state, upper_layer_state})
    {:noreply, state}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_call({:get_state}, _from, state) do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    upper_layer_state = GenServer.call(rb_pname, {:get_state}, :infinity)

    {:reply, {:beb_state, :nothing, upper_layer_state}, state}
  end

  @impl true
  def handle_call({:leave_cluster}, _from, state) do
    # Logger.info("on node #{inspect(node())} BEB is leaving cluster")
    LLGateway.leave_cluster()
    {:stop, :normal, :ok, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @spec beb_deliver(SubHandler.t(), {pid(), term()}) :: :ok
  defp beb_deliver(sub_handler, {from, msg}) do
    # Logger.debug("beb-delivering msg #{inspect(msg)}")
    SubHandler.publish(sub_handler, :beb_deliver, {from, msg})
  end

end
