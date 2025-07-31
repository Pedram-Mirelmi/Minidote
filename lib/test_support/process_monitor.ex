defmodule TestSupport.ProcessMonitor do
  alias Erl2exVendored.Pipeline
  use GenServer
  require Logger

  def start_link(to_monitor_processes) do
    GenServer.start_link(__MODULE__, to_monitor_processes, name: :p_monitor)
  end

  def start(to_monitor_processes) do
    GenServer.start(__MODULE__, to_monitor_processes, name: :p_monitor)
  end


  def stop() do
    GenServer.stop(:p_monitor)
  end

  @impl true
  def init(to_monitor_processes \\ []) do
    # Logger.debug("ProcessMonitor started on node: #{inspect(node())}")

    ll = Keyword.get(to_monitor_processes, :ll, false)
    beb = Keyword.get(to_monitor_processes, :beb, false)
    rb = Keyword.get(to_monitor_processes, :rb, false)
    rcob = Keyword.get(to_monitor_processes, :rcob, false)
    crdt = Keyword.get(to_monitor_processes, :crdt, false)
    if ll do
      Process.monitor(Process.whereis(:ll_p))
    end
    if beb do
      Process.monitor(Process.whereis(:beb_p))
    end
    if rb do
      Process.monitor(Process.whereis(:rb_p))
    end
    if rcob do
      Process.monitor(Process.whereis(:rcob_p))
    end
    if crdt do
      Process.monitor(Process.whereis(:crdt_p))
    end
    # Logger.debug("Successfully monitored ll_p with ref: #{inspect(res)} on node #{inspect(node())}")
    {:ok, %{}}
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, pid, reason}, state) do
    Logger.warning("Process #{inspect(pid)} on node #{inspect(node())} terminated with reason: #{inspect(reason)}")
    # Optionally, you can restart the process or take other actions here
    {:noreply, state}
  end

  @impl true
  def handle_info(msg, state) do
    Logger.warning("Received unexpected message: #{inspect(msg)}")
    {:noreply, state}
  end

  def check_system() do
    ll_alive? = Process.alive?(Process.whereis(:ll_p))
    beb_alive? = Process.alive?(Process.whereis(:beb_p))
    rb_alive? = Process.alive?(Process.whereis(:rb_p))
    rcob_alive? = Process.alive?(Process.whereis(:rcob_p))
    p_monitor_alive? = Process.alive?(Process.whereis(:p_monitor))
    if ll_alive? and beb_alive? and rb_alive? and rcob_alive? and p_monitor_alive? do
      true
    else
      Logger.error("One or more processes are not alive: ll_p: #{ll_alive?}, beb_p: #{beb_alive?}, rb_p: #{rb_alive?}, rcob_p: #{rcob_alive?}, p_monitor: #{p_monitor_alive?}")
      false
    end
  end

end
