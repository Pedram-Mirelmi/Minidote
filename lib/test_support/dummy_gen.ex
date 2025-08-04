defmodule DummyGen do
  require Logger
  use GenServer

  def start_link() do
    pid = GenServer.start_link(__MODULE__, %{}, name: :dummy_gen)
    # Logger.debug("starting dummy: #{inspect(pid)}")
    pid
  end

  def start() do
    pid = GenServer.start(__MODULE__, %{}, name: :dummy_gen)
    # Logger.debug("starting dummy: #{inspect(pid)}")
    pid
  end
  @impl true
  def init(init_arg) do
    {:ok, init_arg}
  end


  def handle_call({:alive?}, _from, state) do
    {:reply, {:alive!}, state}
  end
   @impl true
  def handle_call(_request, _from, state) do
    # Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_cast(_request, state) do
    # Logger.warning("Received an unmatched cast request #{inspect(request)}, on node #{inspect(node())} when state=#{inspect(state)}")
    {:noreply, state}
  end

end
