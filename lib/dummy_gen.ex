defmodule DummyGen do
  require Logger
  use GenServer

  def start_link() do
    pid = GenServer.start_link(__MODULE__, %{}, name: :dummy_gen)
    Logger.debug("starting dummy: #{inspect(pid)}")
    pid
  end

  def start() do
    pid = GenServer.start(__MODULE__, %{}, name: :dummy_gen)
    Logger.debug("starting dummy: #{inspect(pid)}")
    pid
  end

  def init(init_arg) do
    Logger.debug("here! at #{inspect(self())}")
    {:ok, init_arg}
  end


  def handle_call({:alive?}, from, state) do
    {:reply, {:alive!}, state}
  end
   @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, on node #{inspect(node())} when state=#{inspect(state)}")
    {:noreply, state}
  end

end
