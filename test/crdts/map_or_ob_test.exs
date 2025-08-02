defmodule Crdts.Map_OR_OBTest do
  use ExUnit.Case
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
end
