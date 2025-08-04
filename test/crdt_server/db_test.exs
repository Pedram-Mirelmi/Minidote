defmodule CrdtServer.DbTest do
  use ExUnit.Case, async: false
  require Logger
  alias CrdtServer.Db
  alias Minidote.Types
  alias Crdts.CRDT
  alias Crdts.Counter_PN_OB

  def key(i),
    do: {<<"k#{i}">>, Counter_PN_OB, <<"bucket#{i}">>}

  setup_all do
    Logger.info("Testing db started")
    on_exit(fn ->
      Logger.info("Testing db finished")
      :ok
    end)
  end

  setup do
    %{db: Db.new()}
  end

  describe "Db.get/2 and Db.read/2" do
    test "returns initial CRDT if key not present", %{db: db} do
      k = key(1)
      crdt = Db.get(db, k)
      assert CRDT.value(Counter_PN_OB, crdt) == 0

      val = Db.read(db, k)
      assert val == 0
    end

    test "returns stored CRDT if present", %{db: db} do
      k = key(1)
      %{data: data} = Db.direct_update(db, %{k => %Counter_PN_OB{value: 99}})
      assert CRDT.value(Counter_PN_OB, Db.get(%Db{data: data}, k)) == 99
      assert Db.read(%Db{data: data}, k) == 99
    end
  end

  describe "Db.direct_update/2" do
    test "merges new crdts into db", %{db: db} do
      k1 = key(1)
      k2 = key(2)
      crdts_map = %{k1 => %Counter_PN_OB{value: 5}, k2 => %Counter_PN_OB{value: 7}}
      db2 = Db.direct_update(db, crdts_map)
      assert Db.read(db2, k1) == 5
      assert Db.read(db2, k2) == 7
    end
  end

  describe "Db.read_objects/2" do
    test "reads values for multiple keys, initializes missing", %{db: db} do
      k1 = key(1)
      k2 = key(2)
      db = Db.direct_update(db, %{k2 => %Counter_PN_OB{value: 8}})
      values = Db.read_objects(db, [k1, k2])
      assert values == [0, 8]
    end
  end

  describe "Db.batch_apply/3" do
    test "applies a batch of effects to db, multiple keys", %{db: db} do
      k1 = key(1)
      k2 = key(2)

      # Add effects to both keys
      effects = [
        {k1, 10},
        {k2, -5},
        {k1, 2}
      ]

      {:ok, db2, updated_crdts} = Db.batch_apply(db, effects)
      assert Db.read(db2, k1) == 12
      assert Db.read(db2, k2) == -5
      assert updated_crdts[k1] == %Counter_PN_OB{value: 12}
      assert updated_crdts[k2] == %Counter_PN_OB{value: -5}
    end

    test "applies effects using accumulator for intermediate state", %{db: db} do
      k = key(1)
      effects1 = [{k, 5}]
      {:ok, updated_crdts} = Db.batch_apply(db, effects1, update_db?: false)
      # Apply more effects on top of accumulated state
      effects2 = [{k, -2}]
      {:ok, updated_crdts2} = Db.batch_apply(db, effects2, acc_crdts: updated_crdts, update_db?: false)
      # Final value after all effects
      assert updated_crdts2[k] == %Counter_PN_OB{value: 3}
    end
  end

  describe "Db.batch_update/3" do
    test "performs batch update, multiple ops on multiple keys", %{db: db} do
      k1 = key(1)
      k2 = key(2)

      updates = [
        {k1, :increment, []},
        {k1, :increment_by, [9]},
        {k2, :decrement_by, [2]},
        {k2, :increment_by, [5]}
      ]
      {:ok, db2, updated_crdts, downstream_effects} = Db.batch_update(db, updates)
      assert Db.read(db2, k1) == 10
      assert Db.read(db2, k2) == 3
      # Effects are queued in order
      all_effects = :queue.to_list(downstream_effects)
      assert Enum.map(all_effects, fn {_, e} -> e end) == [1, 9, -2, 5]
      assert updated_crdts[k1] == %Counter_PN_OB{value: 10}
      assert updated_crdts[k2] == %Counter_PN_OB{value: 3}
    end

    test "uses accumulator for crdts and effects across calls", %{db: db} do
      k1 = key(1)
      k2 = key(2)

      # First batch
      updates1 = [
        {k1, :increment, []},
        {k2, :increment_by, [5]}
      ]
      # Logger.debug("#{inspect(Db.batch_update(db, updates1, update_db?: false))}")
      {:ok, crdts1, effects1} = Db.batch_update(db, updates1, update_db?: false)
        # case Db.batch_update(db, updates1, update_db?: false) do
        #   {:ok, updated_crdts, downstream_effects} -> {updated_crdts, downstream_effects}
        #   {:ok, _, updated_crdts, downstream_effects} -> {updated_crdts, downstream_effects}
        # end

      # Second batch continues with updated crdts and effects
      updates2 = [
        {k1, :decrement_by, [2]},
        {k2, :decrement, []}
      ]
      {:ok, crdts2, effects2} = Db.batch_update(db, updates2, acc_crdts: crdts1, acc_effects: effects1, update_db?: false)
        # case Db.batch_update(db, updates2, acc_crdts: crdts1, acc_effects: effects1, update_db?: false) do
        #   {:ok, updated_crdts, downstream_effects} -> {updated_crdts, downstream_effects}
        #   {:ok, _, updated_crdts, downstream_effects} -> {updated_crdts, downstream_effects}
        # end

      assert crdts2[k1] == %Counter_PN_OB{value: -1}
      assert crdts2[k2] == %Counter_PN_OB{value: 4}
      # Effects queue is in order and includes all
      all_effects = :queue.to_list(effects2)
      assert Enum.map(all_effects, fn {_, e} -> e end) == [1, 5, -2, -1]
    end

    test "does not update db if update_db? is false", %{db: db} do
      k = key(1)
      updates = [{k, :increment_by, [100]}]
      {:ok, updated_crdts, effects} = Db.batch_update(db, updates, update_db?: false)
      assert Map.has_key?(updated_crdts, k)
      # DB itself not changed
      assert Db.read(db, k) == 0
      # Effects queue as expected
      assert :queue.to_list(effects) == [{k, 100}]
    end
  end

  describe "Db and CRDT integration: realistic mixed scenario" do
    test "simulate sequence of updates/reads/merges on several keys", %{db: db} do
      k1 = key(1)
      k2 = key(2)
      k3 = key(3)

      # Batch 1: increment k1, k2
      updates1 = [
        {k1, :increment_by, [4]},
        {k2, :increment_by, [5]}
      ]
      {:ok, db, _, _} = Db.batch_update(db, updates1)
      # Batch 2: more updates, including to new k3
      updates2 = [
        {k1, :increment_by, [1]},
        {k2, :decrement_by, [2]},
        {k3, :increment, []}
      ]
      {:ok, db, _, _} = Db.batch_update(db, updates2)
      # Batch apply: effect from remote, to k1 and k3
      effects = [
        {k1, 3},
        {k3, 10}
      ]
      {:ok, db, updated_crdts} = Db.batch_apply(db, effects)
      # Final check
      assert Db.read(db, k1) == 8  # (4+1)+3
      assert Db.read(db, k2) == 3  # 5-2
      assert Db.read(db, k3) == 11 # 1+10

      # Integration with direct_update (simulate loading from disk)
      k4 = key(4)
      db = Db.direct_update(db, %{k4 => %Counter_PN_OB{value: 123}})
      assert Db.read(db, k4) == 123
    end
  end
end
