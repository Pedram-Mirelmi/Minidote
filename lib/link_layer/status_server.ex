defmodule LinkLayer.StatusServer do
  alias ElixirSense.Log
  require Logger
  use GenServer


  def start_link() do
    GenServer.start_link(__MODULE__, %{initiated: false}, name: :status_server)
  end

  def start() do
    GenServer.start(__MODULE__, %{initiated: false}, name: :status_server)
  end

  def stop(gracefull \\ false) do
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
    GenServer.call(:status_server, {:initiated?})
  end

  @impl true
  def handle_call({:initiated?}, _from, %{initiated: initiated} = state) do
    # Logger.debug("status queries on node #{inspect(node())}")
    {:reply, initiated, state}
  end

  @impl true
  def handle_call({:set_initiated, initiated}, _from, %{initiated: false} = state) when is_boolean(initiated) do
    # Logger.debug("here on status server!")
    {:reply, :ok, %{state | initiated: initiated}}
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
