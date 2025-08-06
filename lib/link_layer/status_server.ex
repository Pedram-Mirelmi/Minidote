defmodule LinkLayer.StatusServer do
  require Logger
  use GenServer


  @moduledoc """
  The `LinkLayer.StatusServer` module is a lightweight GenServer used to track
  whether a node has successfully joined and initialized in the Minidote cluster.

  It acts as a **readiness flag** for other nodes to determine if a peer is fully
  bootstrapped and ready to participate in CRDT operations or broadcast communication.

  ### Responsibilities:
  - Tracks a single boolean flag `:initiated` representing node readiness.
  - Allows other nodes to quickly check if this node is safe to interact with (e.g. for twin protocol).
  - The primary reason for separating this from the LLGateway is to allow the nodes to query each other's
    status without having to engage with LLGateway process and avoid deadlocks.

    As during the initialization, LLGateway is busy performing the twin protocol and cannot respond
    to such query.

  ### Use Cases:
  - During startup, nodes query their peers via `StatusServer.initiated?/0` to decide
    whether they are eligible for state transfer.
  - A node marks itself as ready using `StatusServer.set_initiated(true)` after fully initializing.

  ### API Summary:
  - `initiated?/0`: Returns `true` if the node is initialized, `false` otherwise.
  - `set_initiated/1`: Marks the node as initialized or uninitialized.
  - `start/0`, `stop/0`: Lifecycle management for the GenServer.

  This simple and lighweight module plays an essential role in **dynamic membership**
  and **twin-protocol state handoff** by avoiding distributed deadlocks!

  See also: `LinkLayer.LLGateway`
  """


  @type state :: %{initiated: boolean()}



  @spec start_link(any()) :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link(_) do
    start_link()
  end

  @spec start_link() :: :ignore | {:error, any()} | {:ok, pid()}
  def start_link() do
    GenServer.start_link(__MODULE__, %{initiated: false}, name: :status_server)
  end

  @spec start() :: :ignore | {:error, any()} | {:ok, pid()}
  def start() do
    GenServer.start(__MODULE__, %{initiated: false}, name: :status_server)
  end

  @spec stop(boolean()) :: :ok
  def stop(gracefull \\ true) do
    try do
      if gracefull do
        GenServer.stop(:status_server)
      else
        case Process.whereis(:status_server) do
          pid when pid != nil ->
            Process.exit(pid, :kill)
            :ok
          nil ->
            :ok
        end
      end
    catch
      :exit, _ ->
        # Logger.warning("status server was already stopped or did not exist!")
        :ok
    end
  end

  @impl true
  @spec init(state()) :: {:ok, any()}
  def init(init_state) do
    {:ok, init_state}
  end


  @spec initiated?() :: boolean()
  def initiated?() do
    pid = Process.whereis(:status_server)
    if(pid != nil and Process.alive?(pid)) do
      GenServer.call(:status_server, {:initiated?})
    else
      false
    end
  end

  @spec set_initiated(boolean()) :: :error | :ok
  def set_initiated(initiated) when is_boolean(initiated) do
    pid = Process.whereis(:status_server)
    if(pid != nil and Process.alive?(pid)) do
      GenServer.call(:status_server, {:set_initiated, true})
      :ok
    else
      :error
    end
  end

  @impl true
  def handle_call({:initiated?}, _from, %{initiated: initiated} = state) do
    # Logger.debug("status queries on node #{inspect(node())}")
    {:reply, initiated, state}
  end

  @impl true
  def handle_call({:set_initiated, new_initiated}, _from, %{} = state) when is_boolean(new_initiated) do
    # Logger.debug("here on status server!")
    {:reply, :ok, %{state | initiated: new_initiated}}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received unhandled call request #{inspect(request)} from #{inspect(from)} when state: #{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received unhandled cast request #{inspect(request)} when state: #{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_info(msg, state) do
    Logger.warning("Received unhandled msg #{inspect(msg)} when state: #{inspect(state)}")
    {:noreply, state}
  end

end
