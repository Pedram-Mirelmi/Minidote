defmodule CrdtServer.DbTest do
  use ExUnit.Case
  alias CrdtServer.Db
  alias CRDTs.Counter_PN_OB
  alias Crdts.CRDT

  @key {"test_key", Counter_PN_OB, "test_bucket"}

  describe "new/0 and get/2" do
    test "get/2 returns initialized CRDT when key not present" do
      db = Db.new()
      crdt = Db.get(db, @key)
      initial = CRDT.new(Counter_PN_OB)
      assert initial == crdt
      assert CRDT.value(Counter_PN_OB, crdt) == 0
    end

    test "get/2 returns stored CRDT when present" do
      initial_crdt = %Counter_PN_OB{value: 10}
      db = %Db{data: Map.put(%{}, @key, initial_crdt)}

      crdt = Db.get(db, @key)
      assert CRDT.value(Counter_PN_OB, crdt) == 10
    end
  end

  describe "read/2" do
    test "read returns initial value for missing key" do
      db = Db.new()
      assert Db.read(db, @key) == CRDT.value(Counter_PN_OB, CRDT.new(Counter_PN_OB))
    end

    test "read returns value of stored CRDT" do
      stored = %Counter_PN_OB{value: 99}
      db = %Db{data: Map.put(%{}, @key, stored)}

      assert Db.read(db, @key) == 99
    end
  end

  describe "get_downstream_effect/3" do
    test "returns error for missing key" do
      db = Db.new()
      assert {:error, :not_found} = Db.get_downstream_effect(db, @key, {:increment, []})
    end

    test "returns downstream effect if key exists" do
      crdt = %Counter_PN_OB{value: 0}
      db = %Db{data: Map.put(%{}, @key, crdt)}

      assert {:ok, 1} = Db.get_downstream_effect(db, @key, {:increment, []})
    end

    test "returns error for invalid update" do
      crdt = %Counter_PN_OB{value: 0}
      db = %Db{data: Map.put(%{}, @key, crdt)}

      assert {:error, _} = Db.get_downstream_effect(db, @key, {:bad_op, []})
    end
  end

  describe "apply_downstream_effect/3" do
    test "applies effect to existing CRDT" do
      db = Db.new()

      # simulate applying effect to a new key
      {:ok, new_db} = Db.apply_downstream_effect(db, @key, 5)
      assert Db.read(new_db, @key) == 5
    end

    test "applies multiple effects in sequence" do
      db = Db.new()

      {:ok, db1} = Db.apply_downstream_effect(db, @key, 3)
      {:ok, db2} = Db.apply_downstream_effect(db1, @key, -2)

      assert Db.read(db2, @key) == 1
    end

    test "returns error if effect is invalid" do
      db = Db.new()
      assert {:error, _} = Db.apply_downstream_effect(db, @key, "bad_effect")
    end
  end
end
