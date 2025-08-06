defmodule CrdtServer.SingleCrdtServer do
  use ExUnit.Case, async: false
  require Logger
  alias TestSupport.ClusterUtility
  alias MinidoteApi
  alias Crdts.Counter_PN_OB

  defp key(i), do: {<<"k#{i}">>, :counter_pn_ob, <<"b#{i}">>}

  setup_all do
    Logger.debug("Testing single crdt server started")
    on_exit(fn ->
      Logger.debug("Testing single crdt server finished")
      :ok
    end)
  end

  setup do
    # Ensure a clean start for each test
    Logger.debug("running setup!")
    :ok = ClusterUtility.start_minidote_on_this_node()
    on_exit(fn ->
      Logger.debug("running tear down!")
      :ok = ClusterUtility.stop_minidote_on_this_node()
    end)
    :ok
  end

  @tag timeout: :infinity
  test "multiple increments and decrements" do
    k = key(2)
    assert {:ok, c} = MinidoteApi.update_objects([{k, :increment_by, [10]}], :ignore)
    Logger.warning("Incremented by 10, clock: #{inspect(c)}")
    assert {:ok, c} = MinidoteApi.update_objects([{k, :decrement_by, [3]}], c)
    Logger.warning("Incremented by 10, clock: #{inspect(c)}")

    assert {:ok, [7]} = MinidoteApi.read_objects([k], c)
  end
end
