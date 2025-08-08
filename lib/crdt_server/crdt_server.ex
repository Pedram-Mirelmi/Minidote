defmodule CrdtServer do
  alias Utility.VectorClock
  alias Crdts.CRDT
  alias Minidote.Types
  alias Broadcasts.RCOB
  alias CrdtServer.State
  use GenServer
  require Logger

  @moduledoc """
  The `CrdtServer` module is the core CRDT process in Minidote, responsible for managing
  and applying CRDT operations while maintaining causal consistency and session guarantees.

  This GenServer handles both `read_objects/2` and `update_objects/2` requests from the API
  layer, interacts with vector clocks, and broadcasts CRDT effects to other nodes using RCOB.

  ### Responsibilities:
  - Handles reads and updates on CRDT objects stored in memory.
  - Maintains a vector clock to track causal history for each node.
  - Suspends requests that arrive with future clocks (session guarantees).
  - Applies remote CRDT effects received via causal broadcast (RCOB).
  - Broadcasts local updates (effects) to all other nodes using `RCOB.broadcast/1`.

  ### Request Semantics:
  - **Update requests**: If causally ready, generate CRDT effects using the `Db` module,
    increment the local vector clock, and broadcast them to peers.
  - **Read requests**: Returns CRDT values if the server's clock is up-to-date.
  - **Session guarantees**: If the incoming request’s clock is ahead, the request is added
    to a `pending_reqs` queue and answered later via `GenServer.reply/2`.

  ### Architecture:
  - Internally delegates to the `State` module for vector clock tracking and pending request handling.
  - Uses the `Db` module for efficient CRDT state access, effect batching, and merging.

  ### Cluster Integration:
  - Listens for `:rcob_deliver` messages from other nodes.
  - Applies incoming CRDT effects and triggers pending requests when dependencies are satisfied.
  - Participates in dynamic membership by sharing and restoring full state.

  See also: `CrdtServer.State`, `CrdtServer.Db`, `Broadcasts.RCOB`, `MinidoteApi`
  """


  @type from_server :: Types.md_node_id()

  @type from_client :: Types.md_client()

  @type crdt_state :: State.t()

  @type transferable_state :: State.transferable_state()

  @type md_full_state :: {:crdt_state, transferable_state()}

  @spec start_link(any()) :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link(_) do
    start_link()
  end


  @spec start_link() :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link() do
    # Logger.info("started start_link on crdt_server")
    pname = Application.get_env(:minidote, :crdt_pname)
    res = GenServer.start_link(__MODULE__, %State{}, name: pname)
    # Logger.info("finished start_link on crdt_server")
    res
  end

  @spec start() :: :ignore | {:error, any()} | {:ok, pid()}
  def start() do
    # Logger.info("started start on crdt_server")
    pname = Application.get_env(:minidote, :crdt_pname)
    res = GenServer.start(__MODULE__, %State{}, name: pname)
    # Logger.info("finished start on crdt_server")
    res
  end

  @spec stop(any()) :: :ok
  def stop(gracefull \\ true) do
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    try do
      if gracefull do
        GenServer.stop(crdt_pname)
      else
        case Process.whereis(crdt_pname) do
          pid when pid != nil ->
            Process.exit(pid, :kill)
            :ok
          nil ->
            :ok
        end
      end
    catch
      :exit, _ ->
        # Logger.warning("CRDT server was already stopped or did not exist!")
        :ok
    end
  end

  @impl true
  @spec init(crdt_state()) :: {:ok, crdt_state()}
  def init(init_arg) do
    # Logger.info("started init on crdt_server")
    {:ok, init_arg}
  end

  @spec read_objects(list(Types.key()), Types.clock()) :: list(CRDT.value())
  def read_objects(keys, clock \\ :ignore) do
    server = Application.get_env(:minidote, :crdt_pname)
    GenServer.call(server, {:read_objects, keys, clock})
  end

  @spec update_objects(list(Types.external_update()), Types.clock()) :: {:ok, Types.clock()}
  def update_objects(updates, clock) do
    server = Application.get_env(:minidote, :crdt_pname)
    GenServer.call(server, {:update_objects, updates, clock}, :infinity)
  end

  @spec leave_cluster() :: any()
  def leave_cluster() do
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    GenServer.call(crdt_pname, {:leave_cluster})
  end


  def handle_call({:read_objects, keys, req_clock}, from_client, %State{vc: server_vc} = state) do
    case State.read_objects(state, keys, from_client, req_clock) do
      {:pending, new_state} -> {:noreply, new_state}
      {:ok, objects} -> {:reply, {objects, server_vc}, state}
    end
  end

  def handle_call({:update_objects, updates, req_clock}, from_client, state) do
    case State.update_objects(state, updates, from_client, req_clock) do
      {:ok, new_state, downstream_effects} ->
        broadcast_to_nodes({:crdt_effects, downstream_effects})
        {:noreply, new_state}
      {:pending, new_state} ->
        {:noreply, new_state}
    end
  end

  @impl true
  def handle_call({:get_state}, _from, %State{} = state) do
    to_send_state = %State{state | pending_reqs: []}
    # Logger.debug("requested state!")
    {:reply, {:crdt_state, to_send_state}, state}
  end

  def handle_call({:leave_cluster}, _from, %State{} = state) do
    # Logger.info("on node #{inspect(node())} CRDT server is leaving cluster")
    RCOB.leave_cluster()
    {:stop, :normal, :ok, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_cast(
    {
      :rcob_deliver,
      {
        _rcob_from,
        {
          from_crdt_server,
          {
            :crdt_effects,
            effects
          }
        }
      }
    },
    %State{} = state
  ) do
    {state, responses, new_effects} =
      state
      |> State.increment_clock(from_crdt_server)
      |> State.apply_downstream_effect(effects)

    state =
      state
      |> broadcast_effects_if_any(new_effects)
      |> respond_pending_update_if(from_crdt_server == Utility.get_node_id())


    Enum.each(responses, fn {from_client, result} ->
      GenServer.reply(from_client, result)
    end)
    {:noreply, state}
  end

  @impl true
  def handle_cast({:rcob_deliver, _msg}, state) do
    # This is a test msg from rcob testing; should not happen in production
    # but happens in rcob testing
    {:noreply, state}
  end

  @impl true
  def handle_cast({:set_state, {:crdt_state, %State{} = new_state}}, %State{pending_reqs: pendings}) do
    {:noreply, %State{new_state | pending_reqs: pendings}}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
    {:noreply, state}
  end



  @impl true
  def handle_info(_msg, state) do
    Logger.warning("Received an unmatched info request")

    {:noreply, state}
  end

  @spec broadcast_to_nodes(term()) :: :ok
  defp broadcast_to_nodes(m) do
    from = Utility.get_node_id()
    broadcast_msg = {from, m}
    RCOB.broadcast(broadcast_msg)
  end

  def broadcast_effects_if_any(state, []) do
    state
  end

  def broadcast_effects_if_any(state, effects) do
    broadcast_to_nodes({:crdt_effects, effects})
    state |> State.increment_my_clock()
  end

  def respond_pending_update_if(state, do_it?) do
    if do_it? do
      case State.dequeue_pend_resp(state) do
        {:ok, new_state, {from_client, response}} ->
          GenServer.reply(from_client, response)
          new_state
        :empty ->
          state
      end
    else
      state
    end
  end



end
