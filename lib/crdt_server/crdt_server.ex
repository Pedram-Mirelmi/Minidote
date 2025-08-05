defmodule CrdtServer do
  alias Crdts.CRDT
  alias Minidote.Types
  alias Broadcasts.RCOB
  alias CrdtServer.State
  use GenServer
  require Logger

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
    GenServer.call(server, {:update_objects, updates, clock})
  end

  @spec leave_cluster() :: any()
  def leave_cluster() do
    crdt_pname = Application.get_env(:minidote, :crdt_pname)
    GenServer.call(crdt_pname, {:leave_cluster})
  end


  def handle_call({:read_objects, keys, request_clock}, from_client, %State{} = state) do
    case State.read_objects(state, keys, from_client, request_clock) do
      {:pending, new_state} -> {:noreply, new_state}
      {:ok, objects} -> {:reply, objects, state}
    end
  end

  def handle_call({:update_objects, updates, request_clock}, from_client, %State{} = state) do
    case State.update_objects(state, updates, from_client, request_clock) do
      {:ok, %State{vc: new_vc} = new_state, downstream_effects} ->
        broadcast_to_nodes({:crdt_effects, downstream_effects})
        {:reply, {:ok, new_vc}, new_state}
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
    {:no}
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
    if from_crdt_server != Utility.get_node_id() do
      # Logger.debug("Received CRDT effects from #{inspect(from_crdt_server)}: #{inspect(effects)}")
      {:ok, new_state, responses, new_effects} = State.apply_downstream_effect(state, from_crdt_server, effects)
      if(new_effects != []) do
        broadcast_to_nodes({:crdt_effects, new_effects})
      end
      Enum.each(responses, fn {from_client, result} ->
        GenServer.reply(from_client, {result, new_state.vc})
      end)
      {:noreply, new_state}
    else
      # Logger.debug("Received CRDT effects from self, ignoring: #{inspect(effects)}")
      {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:rcob_deliver, _msg}, state) do
    # This is a test msg from rcob testing; should not happen in production
    # but happens in rcob testing
    {:noreply, state}
  end

  @impl true
  def handle_cast({:propagate_state, {:crdt_state, %State{} = new_state}}, %State{pending_reqs: pendings}) do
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
end
