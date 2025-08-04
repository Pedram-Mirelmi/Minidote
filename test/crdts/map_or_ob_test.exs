defmodule Crdts.Map_OR_OBTest do
  use ExUnit.Case, async: false
  alias Crdts.Map_OR_OB
  alias Crdts.CRDT

  # Aliases for nested CRDTs
  alias Crdts.Counter_PN_OB
  alias Crdts.Set_AW_OB
  alias Crdts.Register_MV_OB
  alias Crdts.Set_DW_SB

  # Helper to build keys
  defp map_key(type, key), do: {type, key}

  # Test: Empty map value is empty
  test "value/1 of a new map is empty" do
    map = Map_OR_OB.new()
    assert Map_OR_OB.value(map) == %{}
    assert map.entries == %{}
    assert map.deletes == MapSet.new()
  end

  # Test: Single counter in map (add, increment, value, delete, re-add)
  test "single nested counter: update, downstream, affect, delete, re-add" do
    map = Map_OR_OB.new()
    key = map_key(:counter_pn_ob, "c1")

    # Compose update for counter
    update = {:update, key, {:increment, []}}
    assert Map_OR_OB.valid_update?(update)

    {:ok, effect} = Map_OR_OB.downstream(map, update)
    assert Map_OR_OB.valid_effect?(effect)

    {:ok, map2} = Map_OR_OB.affect(map, effect)
    assert map2.entries[key] |> Counter_PN_OB.value() == 1

    # Delete the counter
    del_update = {:delete, key}
    {:ok, del_effect} = Map_OR_OB.downstream(map2, del_update)
    assert Map_OR_OB.valid_effect?(del_effect)
    {:ok, map3} = Map_OR_OB.affect(map2, del_effect)

    # Value shouldn't show deleted
    assert Map_OR_OB.value(map3) == %{}

    # alter for expanded map
    # # Re-add: new effect is applied as if from scratch
    # {:ok, effect2} = Map_OR_OB.downstream(map3, update)
    # {:ok, map4} = Map_OR_OB.affect(map3, effect2)
    # assert map4.entries[key] |> Counter_PN_OB.value() == 1

    # Re-add: new effect is not applied as if from scratch
    {:ok, effect2} = Map_OR_OB.downstream(map3, update)
    {:ok, map4} = Map_OR_OB.affect(map3, effect2)
    assert map4.entries[key] == nil

  end

  # Test: Deep nested map (Map inside Map, 3 levels, with counters, sets, registers)
  test "deeply nested maps with all crdt types" do
    map0 = Map_OR_OB.new()

    k1 = map_key(:map_or_ob, "nested_map")
    k2 = map_key(:counter_pn_ob, "counter_x")
    k3 = map_key(:register_mv_ob, "reg1")
    k4 = map_key(:set_aw_ob, "set1")

    # Level 1: Create nested map and insert a counter into it
    nested_update_1 = {:update, k2, {:increment_by, [5]}}
    map1_update = {:update, k1, {:update, k2, {:increment_by, [5]}}}

    {:ok, eff1} = Map_OR_OB.downstream(map0, map1_update)
    {:ok, map1} = Map_OR_OB.affect(map0, eff1)

    # Insert a register into nested map
    reg_update = {:update, k1, {:update, k3, {:set, ["A"]}}}
    {:ok, reg_eff} = Map_OR_OB.downstream(map1, reg_update)
    {:ok, map2} = Map_OR_OB.affect(map1, reg_eff)

    # Insert a set into nested map
    set_update = {:update, k1, {:update, k4, {:add, [:foo]}}}
    {:ok, set_eff} = Map_OR_OB.downstream(map2, set_update)
    {:ok, map3} = Map_OR_OB.affect(map2, set_eff)

    # Value assertions (read out through full interface)
    v = Map_OR_OB.value(map3)
    nested = v[k1]
    assert nested[k2] == 5
    assert Enum.member?(nested[k4], :foo)
    assert Enum.member?(nested[k3], "A")

    # Level 2: Now create a map nested three deep
    kdeep = map_key(:map_or_ob, "deep")
    kdeep2 = map_key(:map_or_ob, "deeper")
    kcounter = map_key(:counter_pn_ob, "deepest_counter")

    # Update at level 3
    update_deep = {:update, kdeep, {:update, kdeep2, {:update, kcounter, {:increment_by, [42]}}}}
    {:ok, deep_eff} = Map_OR_OB.downstream(map3, update_deep)
    {:ok, map4} = Map_OR_OB.affect(map3, deep_eff)

    v2 = Map_OR_OB.value(map4)
    assert v2[kdeep][kdeep2][kcounter] == 42

    # Delete at deep nested level
    del_deep = {:delete, kdeep}
    {:ok, del_deep_eff} = Map_OR_OB.downstream(map4, del_deep)
    {:ok, map5} = Map_OR_OB.affect(map4, del_deep_eff)

    v3 = Map_OR_OB.value(map5)
    refute Map.has_key?(v3, kdeep)
    # Map itself is still intact
    refute Map.has_key?(map5.entries, kdeep)
    assert MapSet.member?(map5.deletes, kdeep)
  end

  # Test: Mixing different CRDT types in one map
  test "map with counter, set, register, set_dw_sb" do
    m = Map_OR_OB.new()
    k_counter = map_key(:counter_pn_ob, 0)
    k_set = map_key(:set_aw_ob, 1)
    k_reg = map_key(:register_mv_ob, 2)
    k_dwset = map_key(:set_dw_sb, 3)

    # Add counter
    {:ok, eff1} = Map_OR_OB.downstream(m, {:update, k_counter, {:increment_by, [10]}})
    {:ok, m1} = Map_OR_OB.affect(m, eff1)
    # Add set_aw
    {:ok, eff2} = Map_OR_OB.downstream(m1, {:update, k_set, {:add, ["abc"]}})
    {:ok, m2} = Map_OR_OB.affect(m1, eff2)
    # Add register
    {:ok, eff3} = Map_OR_OB.downstream(m2, {:update, k_reg, {:set, ["val"]}})
    {:ok, m3} = Map_OR_OB.affect(m2, eff3)
    # Add state-based set
    {:ok, eff4} = Map_OR_OB.downstream(m3, {:update, k_dwset, {:add, [123]}})
    {:ok, m4} = Map_OR_OB.affect(m3, eff4)

    val = Map_OR_OB.value(m4)
    assert val[k_counter] == 10
    assert Enum.member?(val[k_set], "abc")
    assert Enum.member?(val[k_reg], "val")
    assert MapSet.member?(val[k_dwset], 123)
  end

  # Test: Attempt to apply invalid update/effect
  test "invalid update and effect" do
    m = Map_OR_OB.new()
    bad_update = {:nonsense, :foo}
    refute Map_OR_OB.valid_update?(bad_update)
    bad_effect = {:update, {:not_a_crdt, "foo"}, :bad_effect}
    refute Map_OR_OB.valid_effect?(bad_effect)
  end

  # Test: Deleting non-existent key is safe and idempotent
  test "delete non-existent key does not error or mutate" do
    m = Map_OR_OB.new()
    k = map_key(:counter_pn_ob, "missing")
    del_update = {:delete, k}
    {:ok, del_eff} = Map_OR_OB.downstream(m, del_update)
    {:ok, m2} = Map_OR_OB.affect(m, del_eff)
    # Deleting again is safe
    {:ok, m3} = Map_OR_OB.affect(m2, del_eff)
    assert m2.entries == m3.entries
    assert m2.deletes == m3.deletes
  end

  # Test: Compose a 4-level nested map (map in map in map in map)
  test "4-level deep map updates and deletions" do
    m = Map_OR_OB.new()
    k1 = map_key(:map_or_ob, "a")
    k2 = map_key(:map_or_ob, "b")
    k3 = map_key(:map_or_ob, "c")
    k4 = map_key(:counter_pn_ob, "d")
    # Increment counter at 4th level
    update = {:update, k1, {:update, k2, {:update, k3, {:update, k4, {:increment, []}}}}}
    {:ok, eff} = Map_OR_OB.downstream(m, update)
    {:ok, m2} = Map_OR_OB.affect(m, eff)

    v = Map_OR_OB.value(m2)
    assert v[k1][k2][k3][k4] == 1

    # Delete key at second level, everything under is hidden
    del2 = {:update, k1, {:delete, k2}}
    {:ok, del2_eff} = Map_OR_OB.downstream(m2, del2)
    {:ok, m3} = Map_OR_OB.affect(m2, del2_eff)
    v2 = Map_OR_OB.value(m3)

    assert v2 |> Map.has_key?(k1)

    refute v2[k1] |> Map.has_key?(k2)

    # Underlying keys gone from value
    assert v2[k1] == %{}
    # Internally, k2 is in deletes
    refute Map.has_key?(m3.entries[k1].entries, k2)
  end

  # Test: valid_update? and valid_effect? checks for deeply nested updates/effects
  test "valid_update?/valid_effect? for nested" do
    m = Map_OR_OB.new()
    k1 = map_key(:map_or_ob, :m1)
    k2 = map_key(:counter_pn_ob, :c1)
    # Compose a nested update that is valid
    u = {:update, k1, {:update, k2, {:increment, []}}}
    assert Map_OR_OB.valid_update?(u)
    {:ok, eff} = Map_OR_OB.downstream(m, u)
    assert Map_OR_OB.valid_effect?(eff)
    # Compose a broken effect (not a tuple)
    refute Map_OR_OB.valid_effect?({:update, k1, "bad"})
  end

  test "five-level mixed CRDTs with tombstone blocking further updates" do
    m0 = Map_OR_OB.new()

    k1 = map_key(:map_or_ob, :l1)
    k2 = map_key(:map_or_ob, :l2)
    k3 = map_key(:map_or_ob, :l3)

    k4_set = map_key(:set_tp_exp_sb, :set4)
    k4_reg = map_key(:register_mv_ob, :reg4)
    k4_map = map_key(:map_or_ob, :deep4)

    k5_ctr = map_key(:counter_pn_ob, :ctr5)

    # ── add to Set_TP_Exp_SB at depth-4 ────────────────────────────────────────
    u_set = {:update, k1,
              {:update, k2,
                {:update, k3,
                  {:update, k4_set, {:add, ["elem"]}}}}}
    {:ok, eff_set} = Map_OR_OB.downstream(m0, u_set)
    {:ok, m1}      = Map_OR_OB.affect(m0, eff_set)

    # ── write Register_MV_OB alongside the set ────────────────────────────────
    u_reg = {:update, k1,
              {:update, k2,
                {:update, k3,
                  {:update, k4_reg, {:set, ["v1"]}}}}}
    {:ok, eff_reg} = Map_OR_OB.downstream(m1, u_reg)
    {:ok, m2}      = Map_OR_OB.affect(m1, eff_reg)

    # ── create extra map-branch with a counter five deep ───────────────────────
    u_ctr = {:update, k1,
              {:update, k2,
                {:update, k3,
                  {:update, k4_map,
                    {:update, k5_ctr, {:increment_by, [7]}}}}}}
    {:ok, eff_ctr} = Map_OR_OB.downstream(m2, u_ctr)
    {:ok, m3}      = Map_OR_OB.affect(m2, eff_ctr)

    # ── value assertions before deletes ───────────────────────────────────────
    v3 = Map_OR_OB.value(m3)
    assert Enum.member?(v3[k1][k2][k3][k4_set], "elem")
    assert Enum.member?(v3[k1][k2][k3][k4_reg], "v1")
    assert v3[k1][k2][k3][k4_map][k5_ctr] == 7

    # ── delete whole k3 subtree, turning it into a tombstone ───────────────────
    del_k3 = {:update, k1, {:update, k2, {:delete, k3}}}
    {:ok, eff_del} = Map_OR_OB.downstream(m3, del_k3)
    {:ok, m4}      = Map_OR_OB.affect(m3, eff_del)

    v4 = Map_OR_OB.value(m4)
    refute Map.has_key?(v4[k1][k2], k3)
    assert MapSet.member?(m4.entries[k1].entries[k2].deletes, k3)
    assert m4.deletes == MapSet.new()
    assert m4.entries[k1].entries[k2].entries == Map.new()

    # ── attempt to update into the *deleted* subtree; it must be ignored ───────
    {:ok, eff_ctr2} = Map_OR_OB.downstream(m4, u_ctr)
    {:ok, m5}       = Map_OR_OB.affect(m4, eff_ctr2)
    v5 = Map_OR_OB.value(m5)
    refute Map.has_key?(v5[k1][k2], k3)
  end

  # ┌─────────────────────────────────────────────────────────────────────────────┐
  # │  2. Two parallel deep branches stay isolated from each other               │
  # └─────────────────────────────────────────────────────────────────────────────┘
  test "parallel branches are independent" do
    m0 = Map_OR_OB.new()

    k_left  = map_key(:map_or_ob, :left)
    k_right = map_key(:map_or_ob, :right)

    k_lctr  = map_key(:counter_pn_ob, "lc")
    k_rset  = map_key(:set_aw_ob, "rs")

    # update only the left branch
    ul = {:update, k_left, {:update, k_lctr, {:increment_by, [3]}}}
    {:ok, eff_l} = Map_OR_OB.downstream(m0, ul)
    {:ok, m1}    = Map_OR_OB.affect(m0, eff_l)

    # update only the right branch
    ur = {:update, k_right, {:update, k_rset, {:add, [:thing]}}}
    {:ok, eff_r} = Map_OR_OB.downstream(m1, ur)
    {:ok, m2}    = Map_OR_OB.affect(m1, eff_r)

    val = Map_OR_OB.value(m2)
    assert val[k_left][k_lctr] == 3
    assert Enum.member?(val[k_right][k_rset], :thing)
    refute Map.has_key?(val[k_left], k_rset)
    refute Map.has_key?(val[k_right], k_lctr)
  end

  # ┌─────────────────────────────────────────────────────────────────────────────┐
  # │  3. Nested state-based Set_DW_SB merges correctly across two replicas       │
  # └─────────────────────────────────────────────────────────────────────────────┘
  test "replica convergence with Set_DW_SB deep in map" do
    # two independent replicas
    a0 = Map_OR_OB.new()
    b0 = Map_OR_OB.new()

    k_map = map_key(:map_or_ob, :bucket)
    k_sb  = map_key(:set_dw_sb, :numbers)

    # replica A adds 1
    ua = {:update, k_map, {:update, k_sb, {:add, [1]}}}
    {:ok, ea} = Map_OR_OB.downstream(a0, ua)
    {:ok, a1} = Map_OR_OB.affect(a0, ea)
    {:ok, b1} = Map_OR_OB.affect(b0, ea)   # deliver to B

    # replica B adds 2
    ub = {:update, k_map, {:update, k_sb, {:add, [2]}}}
    {:ok, eb} = Map_OR_OB.downstream(b1, ub)
    {:ok, b2} = Map_OR_OB.affect(b1, eb)
    {:ok, a2} = Map_OR_OB.affect(a1, eb)   # deliver to A

    assert Map_OR_OB.equal?(a2, b2)

    vals = Map_OR_OB.value(a2)
    s = vals[k_map][k_sb]
    assert MapSet.member?(s, 1)
    assert MapSet.member?(s, 2)
  end

  # ┌─────────────────────────────────────────────────────────────────────────────┐
  # │  4. Deep delete followed by shallow re-use of a *sibling* key succeeds      │
  # └─────────────────────────────────────────────────────────────────────────────┘
  test "sibling key remains usable after deep neighbour deletion" do
    m0 = Map_OR_OB.new()

    k_parent   = map_key(:map_or_ob, :root)
    k_dead     = map_key(:map_or_ob, :dead_branch)
    k_alive    = map_key(:map_or_ob, :live_branch)
    k_alive_ct = map_key(:counter_pn_ob, :ctr)

    # build two branches first
    u1 = {:update, k_parent, {:update, k_dead,  {:update, map_key(:counter_pn_ob,:tmp), {:increment,[]}}}}
    u2 = {:update, k_parent, {:update, k_alive, {:update, k_alive_ct, {:increment,[]}}}}

    {:ok, e1} = Map_OR_OB.downstream(m0, u1)
    {:ok, m1} = Map_OR_OB.affect(m0, e1)
    {:ok, e2} = Map_OR_OB.downstream(m1, u2)
    {:ok, m2} = Map_OR_OB.affect(m1, e2)

    # delete the 'dead' branch
    del = {:update, k_parent, {:delete, k_dead}}
    {:ok, e_del} = Map_OR_OB.downstream(m2, del)
    {:ok, m3}    = Map_OR_OB.affect(m2, e_del)

    # now increment again in the live branch – must still work
    inc_live = {:update, k_parent, {:update, k_alive, {:update, k_alive_ct, {:increment_by,[4]}}}}
    {:ok, e_inc} = Map_OR_OB.downstream(m3, inc_live)
    {:ok, m4}    = Map_OR_OB.affect(m3, e_inc)

    val = Map_OR_OB.value(m4)
    assert val[k_parent][k_alive][k_alive_ct] == 5  # 1 + 4
    refute Map.has_key?(val[k_parent], k_dead)
  end
end
