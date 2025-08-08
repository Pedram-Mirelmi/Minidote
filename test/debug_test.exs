defmodule CrdtServer.SingleCrdtServer do
  use ExUnit.Case, async: false
  require Logger
  alias TestSupport.ClusterUtility
  alias MinidoteApi
  alias Crdts.Counter_PN_OB

  defp key(i), do: {<<"k#{i}">>, :counter_pn_ob, <<"b#{i}">>}

  defp ctr_key(i), do: {<<"ctr#{i}">>, :counter_pn_ob, <<"bucket#{i}">>}
  defp set_aw_key(i), do: {<<"setaw#{i}">>, :set_aw_ob, <<"bucket#{i}">>}
  defp reg_key(i), do: {<<"reg#{i}">>, :register_mv_ob, <<"bucket#{i}">>}
  defp set_dw_key(i), do: {<<"setdw#{i}">>, :set_dw_sb, <<"bucket#{i}">>}
  defp map_key(i), do: {<<"map#{i}">>, :map_or_ob, <<"bucket#{i}">>}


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

   describe "Nested Map CRDTs" do
    test "deeply nested maps with inner counters and sets" do
      mkey = map_key(1)
      # prepare inner keys (in value format for Map_OR_OB)
      inner_ctr = {:counter_pn_ob, "ctr"}
      inner_set = {:set_aw_ob, "set"}
      # Add counter at one level
      update1 = {inner_ctr, {:increment_by, [10]}}
      # Add set at one level
      update2 = {inner_set, {:add, [:foo]}}
      # Compose outer update
      batch = [
        {mkey, :update, update1},
        {mkey, :update, update2}
      ]
      {:ok, c} = MinidoteApi.update_objects(batch)
      {:ok, [m], _} = MinidoteApi.read_objects([mkey], c)
      assert m[inner_ctr] == 10
      assert Enum.member?(m[inner_set], :foo)
    end
  end
end
