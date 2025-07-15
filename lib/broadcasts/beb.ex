defmodule Broadcasts.BEB do
  alias Utility.SubHandler
  alias IEx.App
  alias LinkLayer.LLGateway
  alias Utility.SubHandler
  use GenServer
  require Logger

  def start_link() do
    # Logger.info("start_link started on beb")
    beb_pname = Application.get_env(:minidote, :beb_pname)
    res = GenServer.start_link(__MODULE__,
      %{
        sub_handler: SubHandler.new()
      },
      name: beb_pname
    )
    do_initial_sub()
    # Logger.info("finished start_link on beb")
    res
  end

  def start() do
    # Logger.info("start started on beb")
    beb_pname = Application.get_env(:minidote, :beb_pname)
    res = GenServer.start(__MODULE__,
      %{
        sub_handler: SubHandler.new()
      },
      name: beb_pname
    )
    do_initial_sub()

    # Logger.info("finished start on beb")
    res
  end

  defp do_initial_sub() do # subscribe upper leyer to itself
    rb_pname = Application.get_env(:minidote, :rb_pname)
    subscribe({:gen, rb_pname}, :beb_deliver)
  end

  def stop() do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    try do
      GenServer.stop(beb_pname)
    catch
      :exit, _ ->
        Logger.warning("BEB was already stopped or did not exist!")
    end
  end

  @impl true
  def init(init_arg) do
    # Logger.info("init\0 started on beb")
    {:ok, init_arg}
  end

  def broadcast(m) do
    # this node always identifies with its ll_pname pid

    LLGateway.broadcast(m)
  end


  def subscribe(subscription, topic) do
    beb_pname = Application.get_env(:minidote, :beb_pname)
    GenServer.cast(beb_pname, {:subscribe, subscription, topic})
  end

  @impl true
  def handle_cast({:subscribe, subscription, topic}, %{sub_handler: %SubHandler{} = sub_handler}) do
    new_state = %{sub_handler: SubHandler.add_subscription(sub_handler, subscription, topic)}
    # Logger.debug("here in #{inspect(node())}, state: #{inspect(new_state.sub_handler)}")
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:ll_deliver, {from, msg}},  %{sub_handler: %SubHandler{} = sub_handler} = state) do
    # Logger.info("beb-delivered msg #{inspect(msg)} from #{inspect(from)}")
    # trigger beb-deliver
    beb_deliver(sub_handler, {from, msg})
    {:noreply, state}

  end

  @impl true
  def handle_cast(request, state) do
    Logger.warning("Received an unmatched cast request #{inspect(request)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

  @impl true
  def handle_call(request, from, state) do
    Logger.warning("Received an unmatched call request #{inspect(request)} from #{inspect(from)}, when state=#{inspect(state)}")
    {:noreply, state}
  end

   def beb_deliver(sub_handler, {from, msg}) do
    # Logger.debug("beb-delivering msg #{inspect(msg)}")
    SubHandler.publish(sub_handler, :beb_deliver, {from, msg})
    # for sub <- subs do
    #   case sub do
    #     {:gen, pid} ->
    #       GenServer.cast(pid, {:beb_deliver, from, msg})
    #     {:fn, f} ->
    #       f.(from, msg)
    #     other ->
    #       Logger.error("Invalid pattern of sub in the beb! #{inspect(other)}")
    #   end
    # end
  end

end
