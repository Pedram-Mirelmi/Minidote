defmodule CrdtServer.StateTest do
  use ExUnit.Case, async: false

  alias CrdtServer.{State, Db}
  alias Utility.VectorClock
  alias Crdts.CRDT
  alias Crdts.Counter_PN_OB
  alias Crdts.Set_AW_OB
  alias Crdts.Register_MV_OB
  alias Minidote.Types

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------
  defp key(id, type \\ Counter_PN_OB, bucket \\ "bkt"), do: {<<"#{id}">>, type, bucket}
  defp pid1, do: {:client, 1}
  defp pid2, do: {:client, 2}
  defp pid3, do: {:client, 3}
  defp pid4, do: {:client, 4}

  defp k(id, type \\ Counter_PN_OB, bucket \\ "b"), do: {<<"#{id}">>, type, bucket}
  defp vc_here(n),   do: %VectorClock{v: %{Utility.get_node_id() => n}}
  defp pid(n),       do: {:client, n}


  defp vc(node, n), do: %VectorClock{v: %{node => n}}

  # ---------------------------------------------------------------------------
  # 1. Construction & clock primitives
  # ---------------------------------------------------------------------------
  test "new/0 returns empty state" do
    st = State.new()
    assert st.vc.v == %{}
    assert st.pending_reqs == []
    assert :queue.is_empty(st.pend_up_resps)
    assert st.db.data == %{}
  end

  test "increment_clock/2 bumps node counter" do
    st1 = State.new()
    st2 = State.increment_clock(st1, :n1)
    st3 = State.increment_clock(st2, :n1)
    assert st2.vc.v[:n1] == 1
    assert st3.vc.v[:n1] == 2
  end

  # ---------------------------------------------------------------------------
  # 2. update_objects – immediate vs. queued
  # ---------------------------------------------------------------------------
  test "update_objects produces effects and queues response when causally ready" do
    st  = State.new()
    k   = key("ctr")
    upd = [{k, :increment_by, [7]}]

    {:ok, st2, effs} = State.update_objects(st, upd, self(), :ignore)

    # effect produced, not yet in DB
    assert effs == [{k, 7}]
    assert Db.read(st2.db, k) == 0            # DB untouched
    # one response sitting in queue
    assert :queue.to_list(st2.pend_up_resps) == [{self(), {:ok, st2.vc}}]
  end

  test "update_objects is queued when client clock ahead" do
    srv_vc = vc(Utility.get_node_id(), 1)
    cl_vc  = vc(Utility.get_node_id(), 2)
    st0    = %State{State.new() | vc: srv_vc}
    upd    = [{key("ctr"), :increment, []}]

    {:pending, st1} = State.update_objects(st0, upd, pid1(), cl_vc)

    assert st1.pending_reqs == [{pid1(), cl_vc, {:update_objects, upd}}]
    assert :queue.is_empty(st1.pend_up_resps)
  end

  # ---------------------------------------------------------------------------
  # 3. read_objects ­– immediate vs. queued
  # ---------------------------------------------------------------------------
  test "read_objects returns values immediately when causally ready" do
    ctr_key = key("ctr")
    base    = %State{State.new() | db: Db.direct_update(Db.new(), %{ctr_key => CRDT.new(Counter_PN_OB)})}

    assert {:ok, [0]} =
             State.read_objects(base, [ctr_key], pid1(), :ignore)
  end

  test "read_objects queued if client clock ahead" do
    srv_vc = vc(Utility.get_node_id(), 1)
    cl_vc  = vc(Utility.get_node_id(), 3)
    st0    = %State{State.new() | vc: srv_vc}
    k      = key("ctr")

    {:pending, st1} = State.read_objects(st0, [k], pid1(), cl_vc)
    assert st1.pending_reqs == [{pid1(), cl_vc, {:read_objects, [k]}}]
  end

  # ---------------------------------------------------------------------------
  # 4. apply_downstream_effect integrates effect AND processes ready pendings
  # ---------------------------------------------------------------------------
  test "apply_downstream_effect applies remote effect then executes ready update" do
    k          = key("ctr")
    remote_eff = {k, 5}                     # remote «+5»
    upd_ops    = [{k, :increment_by, [2]}]  # pending client inc +2

    srv_vc = vc(Utility.get_node_id(), 1)
    cl_vc  = vc(Utility.get_node_id(), 2)

    st_base =
      %State{State.new() |
        vc:             srv_vc,
        pending_reqs:   [{pid1(), cl_vc, {:update_objects, upd_ops}}]
      }
      |> State.increment_my_clock()     # now clock == 2 (ready)

    {st2, replies, new_effs} =
      State.apply_downstream_effect(st_base, [remote_eff])

    # update executed → downstream effect {k,2}
    assert Enum.member?(new_effs, {k, 2})

    # client replied
    srv_vc2 = VectorClock.increment(srv_vc, Utility.get_node_id())
    assert [{pid1(), {:ok, srv_vc2}}] == replies
    assert srv_vc2 == st_base.vc      # 2

    # DB value == 7
    assert Db.read(st2.db, k) == 7
    assert st2.pending_reqs == []
  end

  test "apply_downstream_effect handles mixed pending reads & updates" do
    k       = key("ctr")
    eff     = {k, 3}
    cl_vc   = vc(Utility.get_node_id(), 2)
    srv_vc  = vc(Utility.get_node_id(), 1)

    pend_u  = {pid1(), cl_vc, {:update_objects, [{k, :increment, []}]}}
    pend_r  = {pid2(), cl_vc, {:read_objects,  [k]}}

    st0 =
      %State{State.new() |
        vc:           srv_vc,
        pending_reqs: [pend_u, pend_r]
      }
      |> State.increment_my_clock()     # clock 2 ⇒ ready

    {st1, replies, effs} =
      State.apply_downstream_effect(st0, [eff])

    # both got replies
    assert Enum.any?(replies, fn {p,_} -> p == pid1() end)
    assert Enum.any?(replies, fn {p,_} -> p == pid2() end)

    # update produced effect {k,1}
    assert Enum.member?(effs, {k, 1})
    assert Db.read(st1.db, k) == 4
    assert st1.pending_reqs == []
  end

  # ---------------------------------------------------------------------------
  # 5. pending response queue mechanics
  # ---------------------------------------------------------------------------
  test "enqueue / dequeue of pend_up_resps queue" do
    st0 = State.new()
    st1 = State.enqueue_pending_response(st0, pid3(), :ok)

    assert :queue.len(st1.pend_up_resps) == 1

    {:ok, st2, {pid, :ok}} = State.dequeue_pend_resp(st1)
    assert pid == pid3()
    assert :queue.is_empty(st2.pend_up_resps)
    assert State.dequeue_pend_resp(st2) == :empty
  end

  # ---------------------------------------------------------------------------
  # 6. Vector-clock-gated flushing of multiple pendings
  # ---------------------------------------------------------------------------
  test "only requests with req_vc ≤ server_vc are processed" do
    k        = key("ctr")
    low_vc   = vc(Utility.get_node_id(), 1)
    high_vc  = vc(Utility.get_node_id(), 5)

    pu_low  = {pid1(), low_vc,  {:update_objects, [{k, :increment, []}]}}
    pu_high = {pid2(), high_vc, {:update_objects, [{k, :increment_by, [4]}]}}

    st0 =
      %State{State.new() |
        vc:           low_vc,
        pending_reqs: [pu_low, pu_high]
      }
      |> State.increment_my_clock()     # server clock 2 (< 5)

    {st1, replies, _} =
      State.apply_downstream_effect(st0, [{k, 1}])

    # only low-vc client replied
    assert Enum.any?(replies, fn {p,_} -> p == pid1() end)
    refute Enum.any?(replies, fn {p,_} -> p == pid2() end)
    # high-vc still pending
    assert Enum.any?(st1.pending_reqs, fn {p,_,_} -> p == pid2() end)
  end

  # ---------------------------------------------------------------------------
  # 7. Db default values through read_objects helper
  # ---------------------------------------------------------------------------
  test "counter default 0, set default ∅, register default []" do
    st   = State.new()
    kctr = key("ctr", Counter_PN_OB)
    kset = key("set", Set_AW_OB)
    kreg = key("reg", Register_MV_OB)

    {:ok, [0, s, r]} =
      State.read_objects(st, [kctr, kset, kreg], self(), :ignore)

    assert MapSet.size(s) == 0
    assert r == []
  end

  # ---------------------------------------------------------------------------
  # 8. Large batch update cycle
  # ---------------------------------------------------------------------------
  test "100 counters updated, effects length 100, db reflects sums" do
    keys    = for i <- 1..100, do: key("c#{i}")
    updates = Enum.map(keys, &{&1, :increment_by, [1]})

    st0 = State.new()
    {:ok, st1, effs} = State.update_objects(st0, updates, self(), :ignore)
    assert length(effs) == 100

    # simulate remote delivery to same replica (clock bump first)
    st1b = State.increment_clock(st1, :r1)
    {st2, _replies, _} = State.apply_downstream_effect(st1b, effs)

    vals = Db.read_objects(st2.db, keys)
    assert Enum.all?(vals, &(&1 == 1))
  end

    # ---------------------------------------------------------------------------
  # 1. pending update becomes ready after local-clock bump (no effects needed)
  # ---------------------------------------------------------------------------
  test "queued update executes after local clock increment + empty effect list" do
    key  = k("ctr")
    upd  = [{key, :increment, []}]

    srv  = vc_here(1)
    cli  = vc_here(2)

    base = %State{State.new() | vc: srv}
    {:pending, st1} = State.update_objects(base, upd, pid(1), cli)

    # now replica advances its own clock to 2
    st2 = State.increment_my_clock(st1)

    # call apply_downstream_effect/3 with empty list just to trigger pending logic
    {st3, replies, effs} = State.apply_downstream_effect(st2, [])

    # downstream effect {key,1} generated
    assert effs == [{key, 1}]
    # reply delivered
    assert [{pid(1), {:ok, st3.vc}}] == replies
    # DB value == 1
    assert Db.read(st3.db, key) == 1
    assert st3.pending_reqs == []
  end

  # ---------------------------------------------------------------------------
  # 2. multiple reads queued, flushed together and see final values
  # ---------------------------------------------------------------------------
  test "pending reads observe values after remote effects applied" do
    k1 = k("a"); k2 = k("b")
    effs = [{k1, 2}, {k2, 3}]

    cli_vc = vc_here(5)
    srv_vc = vc_here(4)

    pend_r1 = {pid(1), cli_vc, {:read_objects, [k1]}}
    pend_r2 = {pid(2), cli_vc, {:read_objects, [k1, k2]}}

    st0 =
      %State{State.new() |
        vc:           srv_vc,
        pending_reqs: [pend_r1, pend_r2]
      }
      |> State.increment_my_clock()         # server clock 5  (ready)

    {st1, replies, _new_effs} =
      State.apply_downstream_effect(st0, effs)

    assert Enum.any?(replies, fn {p,{:ok,objs,_}} -> p==pid(1) and objs==[2] end)
    assert Enum.any?(replies, fn {p,{:ok,objs,_}} -> p==pid(2) and objs==[2,3] end)
    assert st1.pending_reqs == []
  end

  # ---------------------------------------------------------------------------
  # 3. pend_up_resps queue flush via dequeue_pend_resp
  # ---------------------------------------------------------------------------
  test "enqueue then manual dequeue of pending response" do
    st0 = State.new() |> State.enqueue_pending_response(pid(7), :ok)
    assert :queue.len(st0.pend_up_resps) == 1

    {:ok, st1, {pid, :ok}} = State.dequeue_pend_resp(st0)
    assert pid == pid(7)
    assert :queue.is_empty(st1.pend_up_resps)
  end

  # ---------------------------------------------------------------------------
  # 4. two-key batch generates two effects and DB updates after delivery
  # ---------------------------------------------------------------------------
  test "batch update of two keys, effects applied, db reflects increments" do
    k1 = k("x")
    k2 = k("y")
    upd = [{k1,:increment,[]}, {k2,:increment_by,[4]}]

    {:ok, st1, effs} = State.update_objects(State.new(), upd, self(), :ignore)
    assert Enum.sort(effs) == Enum.sort([{k1,1},{k2,4}])
    # DB unchanged yet
    assert Db.read(st1.db,k1) == 0

    st1b = State.increment_my_clock(st1)
    {st2,_r,_} = State.apply_downstream_effect(st1b, effs)
    assert Db.read(st2.db,k1) == 1
    assert Db.read(st2.db,k2) == 4
  end

  # ---------------------------------------------------------------------------
  # 5. sequential remote effect batches merge via acc_crdts logic
  # ---------------------------------------------------------------------------
  test "two successive remote effect batches accumulate correctly" do
    k = k("acc")
    eff1 = {k, 2}
    eff2 = {k, 5}

    st0 = State.new()

    {st1, _, _} = State.apply_downstream_effect(st0, [eff1])
    {st2, _, _} = State.apply_downstream_effect(st1, [eff2])

    # Final value = 7
    assert Db.read(st2.db, k) == 7
  end

  # ---------------------------------------------------------------------------
  # 6. queued updates processed in any order but DB sum is correct
  # ---------------------------------------------------------------------------
  test "unordered ready pendings still yield correct total" do
    key = k("ctr")

    vc2 = vc_here(2)
    base = %State{State.new() | vc: vc_here(1)}    # server clock 1

    u1 = {pid(1), vc2, {:update_objects, [{key,:increment_by,[3]}]}}
    u2 = {pid(2), vc2, {:update_objects, [{key,:increment_by,[7]}]}}

    base2 = %State{base | pending_reqs: [u1,u2]} |> State.increment_my_clock()
    {st3, replies, effs} = State.apply_downstream_effect(base2, [{key,1}])

    assert length(effs) == 2 and Enum.member?(effs,{key,3}) and Enum.member?(effs,{key,7})
    assert Db.read(st3.db,key) == 11
    assert Enum.count(replies) == 2
  end

  # ---------------------------------------------------------------------------
  # 7. apply_downstream_effect with only pending reads returns vector clock
  # ---------------------------------------------------------------------------
  test "read reply carries current server clock" do
    k = k("r1")
    srv = State.new() |> State.increment_my_clock()
    read_req = {pid(3), srv.vc, {:read_objects,[k]}}
    st0 = %State{srv | pending_reqs: [read_req]}

    {_, replies, _} = State.apply_downstream_effect(st0, [])

    pid3 = pid(3)
    vc = srv.vc
    assert [{^pid3, {:ok, [a], ^vc}}] = replies
    assert vc == srv.vc
  end

  # ---------------------------------------------------------------------------
  # 8. remote effect on previously unseen key uses CRDT.new default
  # ---------------------------------------------------------------------------
  test "remote effect creates object from initial state" do
    k = k("new")
    effect = {k, 10}
    {st1, _, _} = State.apply_downstream_effect(State.new(), [effect])
    assert Db.read(st1.db, k) == 10
  end

  # ---------------------------------------------------------------------------
  # 9. pending queue preserves order of insertion
  # ---------------------------------------------------------------------------
  test "pending_reqs order = insertion order (LIFO as implemented)" do
    st0 = State.new()
    cl_vc = vc_here(5)
    st1 = st0
      |> State.update_objects([ {k("a"), :increment, []} ], pid(1), cl_vc)
      |> elem(1)         # st after pending
      |> State.update_objects([ {k("b"), :increment, []} ], pid(2), cl_vc)
      |> elem(1)

    [first, second | _] = st1.pending_reqs
    # second inserted last → appears *first* (head) because we cons head
    assert elem(first,0) == pid(2)
    assert elem(second,0) == pid(1)
  end

  # ---------------------------------------------------------------------------
  # 10. large mixed batch: 50 reads queued, 50 updates immediate
  # ---------------------------------------------------------------------------
  test "50 queued reads + 50 immediate updates – everything converges" do
    reads   = for i<-1..50, do: k("r#{i}")
    updates = for i<-1..50, do: {k("u#{i}"), :increment_by, [i]}

    # insert reads queued at vc 5, server at 4
    st0 = %State{State.new() | vc: vc_here(4)}
    read_reqs = Enum.map(reads, fn k -> {pid(10), vc_here(5), {:read_objects,[k]}} end)
    st1 = %State{st0 | pending_reqs: read_reqs}

    # immediate updates
    {:ok, st2, effs} = State.update_objects(st1, updates, pid(9), :ignore)
    assert length(effs) == 50

    # clock increment + apply effects flushes everything
    st3 = State.increment_my_clock(st2)                # vc 5
    {st4, replies, _} = State.apply_downstream_effect(st3, effs)

    # 50 read replies
    assert Enum.count(Enum.filter(replies, fn {p,_}-> p==pid(10) end)) == 50
    # DB values correct
    vals = Db.read_objects(st4.db, Enum.map(updates, &elem(&1,0)))
    assert vals == Enum.to_list(1..50)
    assert st4.pending_reqs == []
  end
end
