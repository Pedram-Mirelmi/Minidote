defmodule LinkLayer.StatusServer do
  alias ElixirSense.Log
  require Logger
  use GenServer

  def start_link(_) do
    start_link()
  end

  def start_link() do
    GenServer.start_link(__MODULE__, %{initiated: false}, name: :status_server)
  end

  def start() do
    GenServer.start(__MODULE__, %{initiated: false}, name: :status_server)
  end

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
  def init(init_state) do
    {:ok, init_state}
  end


  def initiated?() do
    pid = Process.whereis(:status_server)
    if(pid != nil and Process.alive?(pid)) do
      GenServer.call(:status_server, {:initiated?})
    else
      false
    end
  end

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
