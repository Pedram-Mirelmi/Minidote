defmodule CrdtServer.StateTest do
  use ExUnit.Case
  alias CrdtServer.State
  alias CrdtServer.Db
  alias Crdts.CRDT
  alias CRDTs.Counter_PN_OB
  alias Utility.VectorClock

  # Helper: Create a node id
  defp get_node(id), do: "node#{id}"

  # Helper: Standard test key
  defp key(val), do: {<<"c#{val}">>, Counter_PN_OB, <<"bucket">>}


  # Helper: Setup vector clocks
  defp vc0, do: VectorClock.new()
  defp vc1(node), do: VectorClock.increment(VectorClock.new(), node)
  defp vc2(node1, node2), do: VectorClock.increment(VectorClock.increment(VectorClock.new(), node1), node2)

  describe "new/0" do
    test "returns valid state struct with empty db, vector clock and heap" do
      state = State.new()
      assert %State{db: %Db{}, vc: _vc, pending_reqs: _heap} = state
      # Should be empty db
      assert Db.read(state.db, key(1)) == 0
    end

    test "initialises empty VC, DB and pending queue" do
      s = State.new()
      assert %State{vc: %VectorClock{}, db: %Db{}, pending_reqs: queue} = s
      assert s.vc == VectorClock.new()
      assert Db.read(s.db, key(1)) == 0           # DB starts empty
      assert length(queue) == 0                 # no pending work
    end
  end

  describe "update_objects/4 and read_objects/4: basic execution" do
    test "update applies immediately if vc constraint satisfied" do
      state = State.new()
      node = get_node(1)
      req_vc = vc0()
      updates = [{key(1), :increment_by, [5]}]
      {:ok, state2, effects} = State.update_objects(state, updates, node, req_vc)
      # Should be applied to db
      assert Db.read(state2.db, key(1)) == 5
      # Should produce downstream effects for transmission
      assert is_list(:queue.to_list(effects))
      assert Enum.any?(:queue.to_list(effects), fn {k, v} -> k == key(1) and v == 5 end)
    end

    test "read returns value immediately if vc constraint satisfied" do
      state = State.new()
      node = get_node(1)
      updates = [{key(1), :increment_by, [3]}]
      {:ok, state2, _effects} = State.update_objects(state, updates, node, vc0())
      {:ok, [v]} = State.read_objects(state2, [key(1)], node, vc0())
      assert v == 3
    end

    test "update rejects invalid updates and does not change state" do
      state = State.new()
      node = get_node(1)
      # Use an invalid operation
      bad_updates = [{key(1), :foobar, [1]}]
      assert {:error, _} = State.update_objects(state, bad_updates, node, vc0())
      # No change
      assert Db.read(state.db, key(1)) == 0
    end

    test "update rejects invalid key" do
      state = State.new()
      node = get_node(1)
      # Invalid type in key
      bad_key = {<<"foo">>, :does_not_exist, <<"bucket">>}
      updates = [{bad_key, :increment, []}]
      assert {:error, _} = State.update_objects(state, updates, node, vc0())
    end
  end

  describe "pending requests and causality" do
    test "update is queued if req_vc > server_vc, and applied when vc advances" do
      state = State.new()
      node1 = get_node(1)
      node2 = get_node(2)
      # Simulate another node's update with advanced vc
      req_vc = vc1(node2)
      updates = [{key(2), :increment_by, [7]}]

      {:pending, state2} = State.update_objects(state, updates, node1, req_vc)
      # Should not be in db yet!
      assert Db.read(state2.db, key(2)) == 0

      # Now simulate the effect arrives, so server_vc advances to satisfy req_vc
      effects = [{key(99), 123}] # doesn't matter what, just to increment clock for node2
      {:ok, state3, _resp, _effects2} = State.apply_downstream_effect(state2, node2, effects)
      # Now, the previously pending update should be unblocked and applied
      # Check the db for key(2)
      assert Db.read(state3.db, key(2)) == 7
    end

    test "read is queued if req_vc > server_vc and resolved when vc advances" do
      state = State.new()
      node1 = get_node(1)
      node2 = get_node(2)
      # First, queue a read that requires causality
      req_vc = vc1(node2)
      {:pending, state2} = State.read_objects(state, [key(3)], node1, req_vc)
      # No value yet
      assert Db.read(state2.db, key(3)) == 0

      # Now apply a downstream effect to advance vector clock for node2
      effects = [{key(42), 4}]
      {:ok, state3, responses, _effects2} = State.apply_downstream_effect(state2, node2, effects)
      # Should have unblocked the read and given a response
      # Responses is a queue of tuples {from, [value]}
      resp_list = :queue.to_list(responses)
      assert Enum.any?(resp_list, fn {from, [val]} -> from == node1 and is_integer(val) end)
    end

    test "multiple pending updates and reads are correctly processed as clocks advance" do
      state = State.new()
      node1 = get_node(1)
      node2 = get_node(2)
      node3 = get_node(3)

      # Queue multiple updates and reads with different req_vc
      {:pending, state1} = State.update_objects(state, [{key(1), :increment_by, [1]}], node1, vc1(node2))
      {:pending, state2} = State.update_objects(state1, [{key(2), :increment_by, [2]}], node2, vc1(node3))
      {:pending, state3} = State.read_objects(state2, [key(1)], node3, vc1(node2))

      # Now, advance vector clocks step by step
      # Apply effect for node2, should unlock node1's pending update and node3's read
      {:ok, state4, responses, _effects} = State.apply_downstream_effect(state3, node2, [{key(77), 2}])
      # key(1) should be incremented
      assert Db.read(state4.db, key(1)) == 1
      assert Db.read(state4.db, key(77)) == 2

      # Response for read should be present
      resp_list = :queue.to_list(responses)
      assert resp_list == [{"node1", :ok}, {"node3", [1]}]

      # Now apply effect for node3, should unlock node2's update
      {:ok, state5, _responses2, _effects2} = State.apply_downstream_effect(state4, node3, [{key(88), 5}])
      assert Db.read(state5.db, key(88)) == 5
      assert Db.read(state5.db, key(2)) == 2
    end

    test "unblocks multiple requests in one clock advance" do
      state = State.new()
      node1 = get_node(1)
      node2 = get_node(2)

      # Queue two pending updates for node2
      {:pending, state1} = State.update_objects(state, [{key(1), :increment_by, [2]}], node1, vc1(node2))
      {:pending, state2} = State.update_objects(state1, [{key(2), :increment_by, [3]}], node2, vc1(node2))

      # Now, advance vector clock for node2 with a single effect
      {:ok, state3, _responses, _effects} = State.apply_downstream_effect(state2, node2, [{key(9), 9}])
      # Both keys should be updated
      assert Db.read(state3.db, key(1)) == 2
      assert Db.read(state3.db, key(2)) == 3
    end
  end

  describe "pending queue respects causality ordering" do
    test "update for higher vc is not unlocked before earlier ones" do
      state = State.new()
      node1 = get_node(1)
      node2 = get_node(2)
      node3 = get_node(3)

      # Queue two updates: one for vc1(node2), one for vc2(node2, node3)
      {:pending, state1} = State.update_objects(state, [{key(1), :increment_by, [1]}], node1, vc1(node2))
      {:pending, state2} = State.update_objects(state1, [{key(2), :increment_by, [2]}], node2, vc2(node2, node3))
      # Now advance for node2, only the first should be applied
      {:ok, state3, _responses, _effects} = State.apply_downstream_effect(state2, node2, [{key(1), 7}])
      assert Db.read(state3.db, key(1)) == 8
      assert Db.read(state3.db, key(2)) == 0
      # Now advance for node3
      {:ok, state4, _responses2, _effects2} = State.apply_downstream_effect(state3, node3, [{key(2), 8}])
      assert Db.read(state4.db, key(2)) == 10
    end
  end

  describe "edge cases and robustness" do
    test "update with empty updates returns ok with no effects" do
      state = State.new()
      node = get_node(1)
      {:ok, state2, effects} = State.update_objects(state, [], node, vc0())
      assert state2.db == state.db
      assert :queue.len(effects) == 0
    end

    test "apply_downstream_effect with empty effects does not change db" do
      state = State.new()
      node = get_node(1)
      {:ok, state2, _responses, effects} = State.apply_downstream_effect(state, node, [])
      assert state2.db == state.db
      assert :queue.len(effects) == 0
    end
  end

  describe "read_objects/4 happy path" do
    test "reads immediately when req_vc ⊑ server_vc" do
      s0       = State.new()
      k        = key(1)
      op       = {k, :increment_by, [4]}

      # bring value to 4
      {:ok, s1, _fx} =
        case State.update_objects(s0, [op], self(), VectorClock.new()) do
          {:ok, new_state, fx} -> {:ok, new_state, fx}
        end

      {:ok, [4]} =
        State.read_objects(s1, [k], self(), s1.vc)
    end
  end

  describe "read_objects/4 → pending, then fulfilled after remote effect" do
    test "request is queued until VC catches up" do
      k   = key(1)
      s0  = State.new()

      # client clock is strictly ahead
      client_vc = VectorClock.increment(VectorClock.new(), :client)

      {:pending, s1} =
        State.read_objects(s0, [k], self(), client_vc)

      assert length(s1.pending_reqs) == 1      # one queued read

      # remote replica `:client` sends a downstream effect; VC advances
      {:ok, s2, resp_q, _fx} =
        State.apply_downstream_effect(s1, :client, [])

      # queued read must now be replied to
      [{from, objs}] = :queue.to_list(resp_q)
      assert from == self()
      assert objs   == [0]                        # default value produced
      assert length(s2.pending_reqs) == 0
    end
  end

  describe "update_objects/4 immediate path" do
    test "applies update, returns downstream effects" do
      s0 = State.new()
      k  = key(1)

      {:ok, s1, fx_q} =
        State.update_objects(s0, [{k, :increment_by, [10]}],
                              self(), VectorClock.new())

      # DB is changed right away
      assert Db.read(s1.db, k) == 10
      # Downstream effect is queued
      assert :queue.to_list(fx_q)  == [{k, 10}]
    end
  end

  describe "update_objects/4 → pending, later executed" do
    test "pending update processed as soon as VC matches" do
      s0  = State.new()
      k   = key(1)
      upd = [{k, :increment_by, [5]}]
      vcX = VectorClock.increment(VectorClock.new(), :client)   # future VC

      {:pending, s1} =
        State.update_objects(s0, upd, self(), vcX)

      assert length(s1.pending_reqs) == 1

      # now a message from :client moves server_vc forward
      {:ok, s2, resp_q, fx_q} =
        State.apply_downstream_effect(s1, :client, [])

      # original caller receives :ok
      assert :queue.to_list(resp_q) == [{self(), :ok}]
      # effect generated by update is forwarded
      [{k_ret, 5}] = :queue.to_list(fx_q)
      assert k_ret == k
      # DB really changed
      assert Db.read(s2.db, k) == 5
      assert length(s2.pending_reqs) == 0
    end
  end

  describe "multiple pending updates respect VC ordering" do
    test "lower VC executed first, higher still pending" do
      k = key(1)
      s = State.new()

      vc1 = VectorClock.increment(VectorClock.new(), :node)          # {node:1}
      vc2 = VectorClock.increment(vc1,              :node)           # {node:2}

      {:pending, s} = State.update_objects(s, [{k, :increment, []}],  self(), vc1)
      {:pending, s} = State.update_objects(s, [{k, :increment, []}],  self(), vc2)

      # one update still queued, one queued later
      assert length(s.pending_reqs) == 2

      # Apply effect from :node to reach VC {node:1}; first pending fires
      {:ok, s, resp1, fx1} = State.apply_downstream_effect(s, :node, [])
      assert :queue.to_list(resp1) == [{self(), :ok}]
      assert :queue.to_list(fx1)   == [{k, 1}]         # first increment effect
      assert Db.read(s.db, k) == 1
      assert length(s.pending_reqs) == 1        # second still waiting

      # Another message from :node advances to VC {node:2}
      {:ok, _s_final, resp2, fx2} =
        State.apply_downstream_effect(s, :node, [])

      assert :queue.to_list(resp2) == [{self(), :ok}]
      assert :queue.to_list(fx2)   == [{k, 1}]         # second increment
    end
  end

  describe "apply_downstream_effect/4 with actual effects" do
    test "merges remote CRDT changes into DB" do
      k   = key(1)
      s0  = State.new()

      # remote replica sends +7
      fx  = [{k, 7}]
      {:ok, s1, resp_q, _} =
        State.apply_downstream_effect(s0, :remote, fx)

      assert :queue.to_list(resp_q) == []              # no pending requests
      assert Db.read(s1.db, k) == 7
    end
  end

  describe "invalid update detection" do
    test "rejects malformed key and unknown op" do
      bad_key = {"bad", :no_such_type, "b"}       # invalid type
      s       = State.new()

      {:error, _} =
        State.update_objects(s, [{bad_key, :increment, []}],
                             self(), VectorClock.new())

      k = key(1)
      {:error, _} =
        State.update_objects(s, [{k, :unknown_op, []}], self(), VectorClock.new())
    end
  end

end
