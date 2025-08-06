defmodule Broadcasts.RB do
  alias LinkLayer.LLGateway
  alias Broadcasts.RCOB
  alias Minidote.Types
  alias Utility.SubHandler
  alias Broadcasts.BEB
  use GenServer
  require Logger


  @moduledoc """
  The `Broadcasts.RB` module implements the **Reliable Broadcast (RB)** layer in Minidote's
  broadcast stack, layered directly above BEB.

  RB builds on top of the unreliable `BEB` to guarantee **reliable delivery** of messages:
  if a correct node delivers a message, then all correct nodes will eventually deliver it.

  ### Responsibilities:
  - Receives messages from BEB and deduplicates them using message IDs.
  - Re-broadcasts messages it receives from others to ensure reliable delivery across the cluster.
  - Delivers messages to the upper layer (RCOB) via the `:rb_deliver` topic.
  - Maintains a `delivered` set of unique message IDs to avoid reprocessing.

  ### Characteristics:
  - **Reliable delivery**: Ensures that if one correct node receives a message, all others will eventually receive it too.
  - **At-most-once delivery**: Deduplication is achieved by tracking unique message IDs.

  ### Cluster Integration:
  - Subscribes to BEB via the `:beb_deliver` topic.
  - During the twin protocol, on the old node, appends it own state to the full-state snapshot
    (`:get_state`) and on the new node, grabs its own state and pass it to the upper layers
  - Maintains a local set of delivered IDs (`MapSet`) to support state handoff and deduplication.

  See also: `Broadcasts.BEB`, `Broadcasts.RCOB`, `Utility.SubHandler`, `Utility.generate_unique_id/0`
  """


  @type from :: LLGateway.from()

  @type rb_state :: %{sub_handler: SubHandler.t(), delivered: MapSet.t(Types.unique_id())}

  @type transferable_state :: %{delivered: MapSet.t(term())}

  @type upper_layer_state :: RCOB.transferable_state()

  @type md_full_state :: {:rb_state, transferable_state(), upper_layer_state()}



  @spec start_link(any()) :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link(_) do
    start_link()
  end


  @spec start_link() :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link() do
    # Logger.info("started start_link on rb")
    rb_pname = Application.get_env(:minidote, :rb_pname)
    res = GenServer.start_link(
      __MODULE__,
      %{
        sub_handler: SubHandler.new(),
        delivered: MapSet.new()
      },
      name: rb_pname
    )
    # Logger.info("finished start_link on rb")
    res
  end

  @spec start() :: :ignore | {:error, any()} | {:ok, pid()}
  def start() do
    # Logger.info("started start on rb")
    rb_pname = Application.get_env(:minidote, :rb_pname)
    res = GenServer.start(
      __MODULE__,
      %{
        sub_handler: SubHandler.new(),
        delivered: MapSet.new()
        },
        name: rb_pname
    )
    # Logger.info("finished start on rb")
    res
  end

  @spec stop(any()) :: :ok
  def stop(gracefull \\ true) do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    try do
      if gracefull do
        GenServer.stop(rb_pname)
      else
        case Process.whereis(rb_pname) do
          pid when pid != nil ->
            Process.exit(pid, :kill)
            :ok
          nil ->
            :ok
        end
      end
    catch
      :exit, _ ->
        # Logger.warning("RB was already stopped or did not exist!")
        :ok
    end
  end

  @impl true
  @spec init(rb_state()) :: {:ok, rb_state()}
  def init(%{sub_handler: %SubHandler{} = sub_handler} = init_state) do
    # Logger.info("init\0 started on rb")
    new_sub_handler = do_initial_sub(sub_handler)
    {:ok, %{init_state | sub_handler: new_sub_handler}}
  end

  @spec do_initial_sub(SubHandler.t()) :: SubHandler.t()
  defp do_initial_sub(%SubHandler{} = sub_handler) do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    sub_handler |> subscribe({:gen, rcob_pname}, :rb_deliver)
  end

  @spec subscribe(SubHandler.t(), SubHandler.subscription(), SubHandler.topic()) :: SubHandler.t()
  defp subscribe(sub_handler, subscription, topic) do
    SubHandler.add_subscription(sub_handler, subscription, topic)
  end

  @spec subscribe(SubHandler.subscription(), SubHandler.topic()) :: :ok
  def subscribe(subscription, topic) do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    GenServer.cast(rb_pname, {:subscribe, subscription, topic})
  end

  @spec leave_cluster() :: any()
  def leave_cluster() do
    rb_pname = Application.get_env(:minidote, :rb_pname)
    GenServer.call(rb_pname, {:leave_cluster})
  end


  @spec broadcast(any()) :: :ok
  def broadcast(m) do
    m_id = Utility.generate_unique_id()
    ll_pname = Application.get_env(:minidote, :ll_pname)
    ll_pid = Process.whereis(ll_pname)
    BEB.broadcast({ll_pid, m_id, m})
  end

  @impl true
  def handle_cast({:subscribe, subscription, topic}, %{sub_handler: %SubHandler{} = sub_handler} = state) do
    new_state = %{state | sub_handler: SubHandler.add_subscription(sub_handler, subscription, topic)}
    # Logger.debug("here in #{inspect(node())}, state: #{inspect(new_state.sub_handler)}")
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:beb_deliver, {_beb_from, {from, m_id, msg}}}, %{delivered: delivered, sub_handler: sub_handler} = state) do
    # Logger.debug("rb_delivered msg #{inspect({m_id, msg})} from #{inspect(from)}")
    if not MapSet.member?(delivered, m_id) do
      new_state = %{state | delivered: MapSet.put(delivered, m_id)}
      rb_deliver(sub_handler, {from, msg})
      BEB.broadcast({from, m_id, msg})
      {:noreply, new_state}
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:beb_deliver, _msg}, state) do
    # This is a test msg from beb testing; should not happen in production
    # but happens in beb testing
    {:noreply, state}
  end

  @impl true
  def handle_cast({:set_state, {:rb_state, %{delivered: delivered}, upper_layer_state}}, state) do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    GenServer.cast(rcob_pname, {:set_state, upper_layer_state})
    {:noreply, %{state | delivered: delivered}}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_call({:get_state}, _from, %{delivered: delivered} = state) do
    rcob_pname = Application.get_env(:minidote, :rcob_pname)
    upper_layer_state = GenServer.call(rcob_pname, {:get_state}, :infinity)

    {:reply, {:rb_state, %{delivered: delivered}, upper_layer_state}, state}
  end

  @impl true
  def handle_call({:leave_cluster}, _from, state) do
    BEB.leave_cluster()
    {:stop, :normal, :ok, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_info(msg, state) do
    Logger.warning("Received an unmatched info message #{inspect(msg)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @spec rb_deliver(SubHandler.t(), {pid(), term()}) :: :ok
  defp rb_deliver(sub_handler, {from, msg}) do
    # Logger.debug("rb-delivering msg #{inspect(msg)}")
    SubHandler.publish(sub_handler, :rb_deliver, {from, msg})
  end

end
