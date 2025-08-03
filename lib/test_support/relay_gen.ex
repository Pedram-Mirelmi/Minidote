defmodule TestSupport.RelayGen do
  alias Broadcasts.RCOB
  alias Utility.VectorClock
  use GenServer
  require Logger

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: :relay_gen)
  end

  def start() do
    GenServer.start(__MODULE__, :ok, name: :relay_gen)
  end

  def stop(gracefull \\ false) do
    relay_gen = Application.get_env(:minidote, :relay_gen)
    try do
      if gracefull do
        GenServer.stop(relay_gen)
      else
        case Process.whereis(relay_gen) do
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
  def init(_) do
    # Logger.debug("RelayGen started on node: #{inspect(node())}")
    {:ok, %{}}
  end

  def initialize_causal_relay(n_nodes, n_relays, reply_to) do
    GenServer.cast(:relay_gen, {:initialize_causal_relay, n_nodes, n_relays, reply_to})
  end

  def get_msgs_received() do
    GenServer.call(:relay_gen, :get_msgs_received, :infinity)
  end

  @impl true
  def handle_call(:get_msgs_received, from,
    %{
        n_nodes: n_nodes,
        n_relays: n_relays,
        n_init_msgs: n_init_msgs,
        n_msgs_received: n_msgs_received,
        history: history
        } = state
  ) do
    if n_msgs_received != expected_n_msgs(n_nodes, n_relays, n_init_msgs) do
        # Logger.debug("on node #{inspect(node())}, history pending from is: #{inspect(from)}, state keys are: #{inspect(Map.keys(state))}")
        {:noreply, Map.put(state, :reply_to, from)}
    else
      {:reply, history, state}
    end
  end

  @impl true
  def handle_call(_request, _from, state) do
    {:reply, :ok, state}
  end

  @impl true
  def handle_cast({:initialize_causal_relay, n_nodes, n_relays, n_init_msgs}, %{} = state) do
    new_state = %{
      n_nodes: n_nodes,
      n_relays: n_relays,
      n_init_msgs: n_init_msgs,
      n_msgs_received: 0,
      vc: VectorClock.new() |> VectorClock.increment(node()),
      history: %{}
    }
    {:noreply, new_state}
  end

  @impl true
  def handle_cast(
      {
        :rcob_deliver,
        {from, {id, msg_vc, relay_count}}
      },
      %{
        n_nodes: n_nodes,
        n_relays: n_relays,
        n_init_msgs: n_init_msgs,
        n_msgs_received: n_msgs_received,
        vc: gen_vc,
        history: history
        } = state
  ) do
    # Logger.debug("on node #{inspect(node())} rcob-delivered from #{inspect(from)} with id: #{inspect(id)}, vc: #{inspect(vc)}, relay_count: #{relay_count}, n_msgs_received: #{n_msgs_received}")
    if from === nil do
        Logger.warning("Received a causality callback with nil from, id: #{inspect(id)}, vc: #{inspect(gen_vc)}, relay_count: #{relay_count}")
    end

    new_gen_vc = gen_vc |>
      VectorClock.increment(node(from)) |>
      VectorClock.increment(node())


    # Logger.debug("on node #{inspect(node())} relay-rcob-delivered msg with id #{inspect(id)} from #{inspect(node(from))} msg_vc: #{inspect(msg_vc)}, new_gen_vc: #{inspect(new_gen_vc)}")

    msg_vc =
      if msg_vc == nil do
        new_gen_vc
      else
        msg_vc
      end


    prev_msgs_from_this_id = Map.get(history, id, [])
    if (length(prev_msgs_from_this_id) > 0) do
      prev_msg_vc = List.first(prev_msgs_from_this_id)
      if (VectorClock.leq(msg_vc, prev_msg_vc)) and (not VectorClock.leq()) do
        Logger.warning("on node #{inspect(node())} causality broke in relay gen: prev: #{inspect(prev_msg_vc)} vs #{inspect(msg_vc)}")
      end
    end
    msgs_from_this_id = [msg_vc | prev_msgs_from_this_id]
    new_history = Map.put(history, id, msgs_from_this_id)


    new_msg_vc = new_gen_vc
    if relay_count < n_relays do
      RCOB.broadcast({id, new_msg_vc, relay_count + 1})
      if n_msgs_received == expected_n_msgs(n_nodes, n_relays, n_init_msgs) do
        Logger.warning("Received all expected messages, but not reached relay count!")
      end
    end
    new_n_msgs_received = n_msgs_received + 1

    if new_n_msgs_received > expected_n_msgs(n_nodes, n_relays, n_init_msgs) do
      Logger.warning("Received more messages than expected! n_msgs_received: #{new_n_msgs_received}, expected: #{expected_n_msgs(n_nodes, n_relays, n_init_msgs)}")
    end

    if new_n_msgs_received == expected_n_msgs(n_nodes, n_relays, n_init_msgs) do
      case Map.get(state, :reply_to) do
        nil ->
          # Logger.debug("on node #{inspect(node())} ready to reply, but no reply_to set, state keys are: #{inspect(Map.keys(state))}")
          nil
        reply_to ->
            GenServer.reply(reply_to, history)
      end
    end

    {:noreply, %{state | history: new_history, n_msgs_received: new_n_msgs_received, vc: new_gen_vc}}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}")
    {:noreply, state}
  end
  @impl true
  def handle_info(msg, state) do
    Logger.warning("Received an unmatched info request #{inspect(msg)}")
    {:noreply, state}
  end


  defp expected_n_msgs(n_nodes, n_relays, n_init_msgs) do
    n_init_msgs * Integer.floor_div((Integer.pow(n_nodes, n_relays+1) - 1), (n_nodes - 1))
  end
end
