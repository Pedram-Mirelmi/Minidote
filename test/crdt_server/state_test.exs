# defmodule CrdtServer.StateTest do
#   use ExUnit.Case

#   alias CrdtServer.State
#   alias CrdtServer.Db
#   alias Utility.VectorClock
#   alias Crdts.CRDT
#   alias Minidote.Types

#   # Setup: Shortcuts for test CRDT keys and updates
#   defp test_key(name, crdt \\ :counter_pn_ob, bucket \\ "bkt"), do: {name, crdt, bucket}

#   # Dummy client PIDs (could also use self())
#   defp pid1, do: {:test_client, 1}
#   defp pid2, do: {:test_client, 2}

#   # Test vector clocks for causality checks
#   defp vc(id, v), do: %VectorClock{v: %{id => v}}
#   defp merge_vc(vc1, vc2), do: VectorClock.merge(vc1, vc2)

#   ##############################################################################
#   # 1. State creation, basic update, and clock increment
#   ##############################################################################
#   test "new state is empty and vector clock is zero" do
#     state = State.new()
#     # assert %State{vc: %VectorClock{}, db: %Db{}, pending_reqs: []} = state
#     assert state.vc.v == %{}
#   end

#   test "increment_clock advances the vector clock for a node" do
#     state = State.new()
#     node = :n1
#     state2 = State.increment_clock(state, node)
#     assert state2.vc.v[node] == 1
#     state3 = State.increment_clock(state2, node)
#     assert state3.vc.v[node] == 2
#   end

#   ##############################################################################
#   # 2. update_objects: applies updates if clock is up-to-date
#   ##############################################################################
#   test "update_objects applies update when clock is :ignore" do
#     state = State.new()
#     key = test_key("ctr", :counter_pn_ob)
#     update = [{key, :increment_by, [7]}]
#     {:pending, state2, effects} = State.update_objects(state, update, pid1(), :ignore)
#     # Effect should be correct and state should have pending response for this vc
#     assert Enum.count(effects) == 1
#     [{ekey, eff}] = effects
#     assert ekey == key
#     # Pending responses contains correct client and response
#     assert Map.values(state2.pending_responses) |> Enum.flat_map(& &1) |> Enum.any?(fn {pid, :ok} -> pid == pid1() end)
#   end

#   test "update_objects queues the request if clock is ahead" do
#     state = State.new()
#     client_vc = vc(:client, 2)
#     server_vc = vc(:client, 1)
#     state = %State{state | vc: server_vc}
#     key = test_key("ctr", :counter_pn_ob)
#     update = [{key, :increment, []}]
#     {:pending, state2} = State.update_objects(state, update, pid1(), client_vc)
#     assert state2.pending_reqs == [{pid1(), client_vc, {:update_objects, update}}]
#   end

#   ##############################################################################
#   # 3. read_objects: returns objects if causally ready, else queues
#   ##############################################################################
#   test "read_objects returns value when clock is up-to-date" do
#     state = State.new()
#     key = test_key("ctr", :counter_pn_ob)
#     state = %State{state | db: Db.direct_update(state.db, %{key => CRDT.new(Crdts.Counter_PN_OB)})}
#     {:ok, [v]} = State.read_objects(state, [key], pid1(), :ignore)
#     assert v == 0
#   end

#   test "read_objects queues when clock is ahead" do
#     server_vc = vc(:srv, 1)
#     client_vc = vc(:srv, 2)
#     state = %State{State.new() | vc: server_vc}
#     key = test_key("ctr", :counter_pn_ob)
#     {:pending, state2} = State.read_objects(state, [key], pid1(), client_vc)
#     assert state2.pending_reqs == [{pid1(), client_vc, {:read_objects, [key]}}]
#   end

#   ##############################################################################
#   # 4. apply_downstream_effect: applies effects, processes ready pending reqs, and returns new state
#   ##############################################################################
#   test "apply_downstream_effect applies effects and processes pending updates atomically" do
#     # Prepare initial state and a pending update that is not yet causally ready
#     key = test_key("ctr", :counter_pn_ob)
#     server_vc = vc(:n1, 1)
#     client_vc = vc(:n1, 2)
#     effect = {key, 5} # Suppose this increments counter by 5
#     update = [{key, :increment_by, [2]}]
#     pending_req = {pid1(), client_vc, {:update_objects, update}}
#     state = %State{
#       State.new() |
#       vc: server_vc,
#       pending_reqs: [pending_req]
#     }
#     # Now, apply a downstream effect and bump server clock to catch up
#     {:ok, state2, responses, new_effects} = State.apply_downstream_effect(state, [effect])
#     # Now the pending request should have been processed (since server_vc caught up)
#     assert Enum.any?(responses, fn {pid, {:ok, _}} -> pid == pid1() end)
#     # Check that new_effects contains the effect from the processed pending update
#     assert Enum.any?(new_effects, fn {k, _} -> k == key end)
#     # The pending_reqs should be empty now
#     assert state2.pending_reqs == []
#     # The database should reflect the updated value (should be 7, i.e., 5 from effect + 2 from update)
#     value = Db.read(state2.db, key)
#     assert value == 7
#   end

#   test "apply_downstream_effect processes multiple pending reads and updates in order" do
#     # Prepare state with two pendings (read and update)
#     key = test_key("ctr", :counter_pn_ob)
#     effect = {key, 3}
#     client_vc = vc(:n1, 2)
#     server_vc = vc(:n1, 1)
#     pend_update = {pid1(), client_vc, {:update_objects, [{key, :increment, []}]}}
#     pend_read   = {pid2(), client_vc, {:read_objects, [key]}}
#     state = %State{
#       State.new() |
#       vc: server_vc,
#       pending_reqs: [pend_update, pend_read]
#     }
#     # apply effect so clock is now caught up
#     {:ok, state2, responses, new_effects} = State.apply_downstream_effect(state, [effect])
#     # Should have responded to both pids
#     assert Enum.any?(responses, fn {pid, _} -> pid == pid1() end)
#     assert Enum.any?(responses, fn {pid, _} -> pid == pid2() end)
#     # The effect from pending update should be present
#     assert Enum.any?(new_effects, fn {k, _} -> k == key end)
#     # Value should reflect both effects
#     value = Db.read(state2.db, key)
#     # From effect: 3; then increment by 1 from pending update
#     assert value == 4
#   end

#   ##############################################################################
#   # 5. pending_responses and extract_ready_responses
#   ##############################################################################
#   test "pending responses are released when server clock catches up" do
#     key = test_key("ctr", :counter_pn_ob)
#     resp_vc = vc(:n1, 1)
#     state = State.new()
#     state2 = :erlang.map_put(state, :pending_responses, %{resp_vc => [{pid1(), :ok}]})
#     # Simulate catch-up: ready responses should be extracted and returned
#     {ready, rem} = :erlang.apply(State, :extract_ready_responses, [state2.pending_responses, vc(:n1, 1)])
#     assert Enum.any?(ready, fn {pid, :ok} -> pid == pid1() end)
#     assert rem == %{}
#   end

#   ##############################################################################
#   # 6. Internal edge cases: multiple pending reqs, atomicity, and clock gaps
#   ##############################################################################
#   test "multiple pending requests with varying clocks: only ready ones are processed" do
#     k = test_key("ctr", :counter_pn_ob)
#     low_vc  = vc(:n1, 1)
#     high_vc = vc(:n1, 5)
#     pend1 = {pid1(), low_vc, {:update_objects, [{k, :increment, []}]}}
#     pend2 = {pid2(), high_vc, {:update_objects, [{k, :increment_by, [2]}]}}
#     state = %State{State.new() | vc: low_vc, pending_reqs: [pend1, pend2]}
#     # Apply effect bumps server clock to high_vc, so both become ready
#     {:ok, state2, responses, _effects} = State.apply_downstream_effect(state, [{k, 1}, {k, 2}])
#     assert length(responses) == 2
#     assert state2.pending_reqs == []
#   end

#   test "split_updates_and_reads correctly separates pending reads and updates" do
#     k = test_key("a", :counter_pn_ob)
#     u1 = {pid1(), vc(:n,1), {:update_objects, [{k, :increment, []}]}}
#     r1 = {pid2(), vc(:n,1), {:read_objects, [k]}}
#     u2 = {pid1(), vc(:n,1), {:update_objects, [{k, :decrement, []}]}}
#     {updates, reads} = :erlang.apply(State, :split_updates_and_reads, [[u1, r1, u2]])
#     assert Enum.all?(updates, fn {_, _, {:update_objects, _}} -> true; _ -> false end)
#     assert Enum.all?(reads,   fn {_, _, {:read_objects, _}}   -> true; _ -> false end)
#     assert Enum.count(updates) == 2
#     assert Enum.count(reads)   == 1
#   end

#   # You could add more: testing the corner cases of the internal extraction helpers
# end
