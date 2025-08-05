defmodule MinidoteApiValidationTest do
  use ExUnit.Case, async: true
  alias Crdts.Set_AW_OB
  alias Crdts.Register_MV_OB
  alias Crdts.Set_DW_SB
  alias Crdts.Counter_PN_OB
  alias MinidoteApi
  alias Crdts.CRDT
  require Crdts.CRDT

  @valid_crdt_atom :counter_pn_ob
  @valid_crdt_type CRDT.crdt_type(@valid_crdt_atom)
  @valid_bucket "bucket"
  @valid_ec_key_bin "ec_key1"
  @valid_sc_key_bin "sc_key1"
  @other_crdt_atom :set_aw_ob
  @other_crdt_type CRDT.crdt_type(@other_crdt_atom)

  @valid_update_ops [:increment, :decrement, :increment_by, :decrement_by]
  @valid_update_args [1]

  @invalid_crdt_atom :not_a_crdt
  @invalid_key_bin 12345
  @invalid_bucket :bad_bucket


  defp ec_key(key_bin, crdt_atom, bucket \\ "bkt"),        do: {key_bin, crdt_atom, bucket}
  defp sc_key(key_bin, crdt_atom, bucket \\ "bkt"),        do: {"sc_" <> key_bin, crdt_atom, bucket}
  defp ctr_inc_update(key),                               do: {key, :increment, []}
  defp set_add_update(key, elem),                         do: {key, :add, [elem]}
  defp reg_set_update(key, value),                        do: {key, :set, [value]}


  describe "validate_key/1" do
    test "valid ec key returns correct type" do
      {space, {_, type, _}} = MinidoteApi.validate_key({@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket})
      assert space == :ec
      assert CRDT.is_valid_type?(type)
    end

    test "valid sc key returns correct type" do
      {space, {_, type, _}} = MinidoteApi.validate_key({@valid_sc_key_bin, @valid_crdt_atom, @valid_bucket})
      assert space == :sc
      assert CRDT.is_valid_type?(type)
    end

    test "valid key with other CRDT type" do
      {space, {_, type, _}} = MinidoteApi.validate_key({@valid_ec_key_bin, @other_crdt_atom, @valid_bucket})
      assert space == :ec
      assert CRDT.is_valid_type?(type)
    end

    test "invalid key: wrong crdt atom" do
      assert MinidoteApi.validate_key({@valid_ec_key_bin, @invalid_crdt_atom, @valid_bucket}) == :invalid
    end

    test "invalid key: non-binary key_bin" do
      assert MinidoteApi.validate_key({@invalid_key_bin, @valid_crdt_atom, @valid_bucket}) == :invalid
    end

    test "invalid key: not a tuple" do
      assert MinidoteApi.validate_key(:not_a_tuple) == :invalid
      assert MinidoteApi.validate_key([@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket]) == :invalid
    end
  end

  describe "validate_keys/1" do
    test "all valid ec keys, check transformation" do
      keys = [
        {@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket},
        {"ec_key2", @other_crdt_atom, @valid_bucket}
      ]
      {:ec, transformed} = MinidoteApi.validate_keys(keys)
      assert Enum.all?(transformed, fn {_, type, _} -> CRDT.is_valid_type?(type) end)
      assert length(transformed) == 2
    end

    test "all valid sc keys, check transformation" do
      keys = [
        {@valid_sc_key_bin, @valid_crdt_atom, @valid_bucket},
        {"sc_key2", @other_crdt_atom, @valid_bucket}
      ]
      {:sc, transformed} = MinidoteApi.validate_keys(keys)
      assert Enum.all?(transformed, fn {_, type, _} -> CRDT.is_valid_type?(type) end)
      assert length(transformed) == 2
    end

    test "mixed key spaces returns invalid" do
      keys = [
        {@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket},
        {@valid_sc_key_bin, @valid_crdt_atom, @valid_bucket}
      ]
      assert MinidoteApi.validate_keys(keys) == :invalid
    end

    test "empty keys returns :empty" do
      assert MinidoteApi.validate_keys([]) == :empty
    end

    test "invalid key in list returns :invalid" do
      keys = [
        {@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket},
        {:invalid_key, @valid_crdt_atom, @valid_bucket}
      ]
      assert MinidoteApi.validate_keys(keys) == :invalid
    end

    test "all invalid keys returns :invalid" do
      keys = [
        {:invalid_key, @invalid_crdt_atom, @invalid_bucket},
        {:invalid_key, @invalid_crdt_atom, @invalid_bucket}
      ]
      assert MinidoteApi.validate_keys(keys) == :invalid
    end

    test "single valid key" do
      keys = [{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}]
      {:ec, [{_, type, _}]} = MinidoteApi.validate_keys(keys)
      assert CRDT.is_valid_type?(type)
    end

    test "single invalid key" do
      keys = [{@invalid_key_bin, @valid_crdt_atom, @valid_bucket}]
      assert MinidoteApi.validate_keys(keys) == :invalid
    end
  end

  describe "validate_updates/1" do
    test "valid ec updates, check transformation" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :increment_by, [1]},
        {{"ec_key2", @valid_crdt_atom, @valid_bucket}, :decrement_by, [1]}
      ]
      {:ec, valid_list} = MinidoteApi.validate_updates(updates)
      assert length(valid_list) == 2
      Enum.each(valid_list, fn {key, op, args} ->
        {_key_bin, crdt_type, _bucket} = key
        assert CRDT.is_valid_type?(crdt_type)
        assert op in @valid_update_ops
        assert args == [1]
      end)
    end

    test "valid sc updates, check transformation" do
      updates = [
        {{@valid_sc_key_bin, @valid_crdt_atom, @valid_bucket}, :increment_by, [1]},
        {{"sc_key2", @valid_crdt_atom, @valid_bucket}, :decrement_by, [1]}
      ]
      {:sc, valid_list} = MinidoteApi.validate_updates(updates)
      assert length(valid_list) == 2
      Enum.each(valid_list, fn {key, op, args} ->
        {_key_bin, crdt_type, _bucket} = key
        assert CRDT.is_valid_type?(crdt_type)
        assert op in @valid_update_ops
        assert args == [1]
      end)
    end

    test "valid updates with different CRDT types" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :increment_by, [1]},
        {{"ec_key2", @other_crdt_atom, @valid_bucket}, :add, ["foo"]}
      ]
      {:ec, valid_list} = MinidoteApi.validate_updates(updates)
      assert length(valid_list) == 2
      Enum.each(valid_list, fn {key, _op, _args} ->
        {_key_bin, crdt_type, _bucket} = key
        assert CRDT.is_valid_type?(crdt_type)
      end)
    end

    test "mixed key spaces in updates returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :increment, [1]},
        {{@valid_sc_key_bin, @valid_crdt_atom, @valid_bucket}, :decrement, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "invalid update operation returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :invalid_op, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "invalid key in updates returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :increment, [1]},
        {:invalid_key, :increment, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "empty updates returns :empty" do
      assert MinidoteApi.validate_updates([]) == :empty
    end

    test "all invalid updates returns :invalid" do
      updates = [
        {{@invalid_key_bin, @invalid_crdt_atom, @invalid_bucket}, :invalid_op, [1]},
        {{@invalid_key_bin, @invalid_crdt_atom, @invalid_bucket}, :invalid_op, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "single valid update" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :increment_by, [1]}
      ]
      {:ec, [single]} = MinidoteApi.validate_updates(updates)
      {key, op, args} = single
      {_key_bin, crdt_type, _bucket} = key
      assert CRDT.is_valid_type?(crdt_type)
      assert op == :increment_by
      assert args == [1]
    end

    test "single invalid update" do
      updates = [
        {{@invalid_key_bin, @valid_crdt_atom, @valid_bucket}, :increment_by, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "update with invalid args returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :increment_by, :not_a_list}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "update with missing tuple elements returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom}, :increment, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "update with extra tuple elements returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket, :extra}, :increment, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "update with nil key returns :invalid" do
      updates = [
        {nil, :increment, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "update with nil op returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, nil, [1]}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end

    test "update with nil args returns :invalid" do
      updates = [
        {{@valid_ec_key_bin, @valid_crdt_atom, @valid_bucket}, :increment, nil}
      ]
      assert MinidoteApi.validate_updates(updates) == :invalid
    end
  end

    describe "validate_key/1 (2)" do
    test "returns {:ec, transformed_key} for normal key" do
      key       = ec_key("k", :counter_pn_ob)
      {:ec, {bin, mod, bkt}} = MinidoteApi.validate_key(key)
      assert bin == "k"
      assert mod == Crdts.Counter_PN_OB
      assert bkt == "bkt"
    end

    test "returns {:sc, _} when key_bin starts with sc_" do
      key = sc_key("k", :set_aw_ob, "bucket")
      assert {:sc, {"sc_k", Set_AW_OB, "bucket"}} = MinidoteApi.validate_key(key)
    end

    test "rejects when crdt atom is unknown" do
      assert :invalid =
               MinidoteApi.validate_key({"k", :non_existing_crdt, "b"})
    end

    test "rejects non-binary key_bin or malformed tuple" do
      assert :invalid = MinidoteApi.validate_key({:not_bin, :counter_pn_ob, "b"})
      assert :invalid = MinidoteApi.validate_key({"k", :counter_pn_ob})          # arity 2
      assert :invalid = MinidoteApi.validate_key("just_a_string")
    end
  end

  # ---------------------------------------------------------------------------
  #  validate_keys/1
  # ---------------------------------------------------------------------------

  describe "validate_keys/1 (2)" do
    test "accepts homogeneous EC key list and preserves order" do
      k1 = ec_key("a", :counter_pn_ob)
      k2 = ec_key("b", :set_aw_ob)
      {:ec, [t1, t2]} = MinidoteApi.validate_keys([k1, k2])
      assert {_, Counter_PN_OB, _} = t1
      assert {_, Set_AW_OB, _}    = t2
    end

    test "accepts homogeneous SC key list" do
      k1 = sc_key("c", :counter_pn_ob)
      k2 = sc_key("d", :register_mv_ob)
      assert {:sc, _} = MinidoteApi.validate_keys([k1, k2])
    end

    test "returns :empty for []" do
      assert :empty = MinidoteApi.validate_keys([])
    end

    test "rejects list with mixed key-spaces" do
      assert :invalid =
               MinidoteApi.validate_keys([ec_key("x", :counter_pn_ob),
                                          sc_key("y", :counter_pn_ob)])
    end

    test "rejects list containing an invalid key" do
      bad = {"bad", :fake, "b"}
      assert :invalid =
               MinidoteApi.validate_keys([ec_key("good", :set_dw_sb), bad])
    end
  end

  # ---------------------------------------------------------------------------
  #  validate_update/1
  # ---------------------------------------------------------------------------

  describe "validate_update/1" do
    test "valid counter increment update (EC)" do
      key = ec_key("ctr", :counter_pn_ob)
      {:ec, {tkey, :increment, []}} = MinidoteApi.validate_update(ctr_inc_update(key))
      assert elem(tkey, 1) == Counter_PN_OB
    end

    test "valid set add update (SC)" do
      key = sc_key("setkey", :set_aw_ob)
      assert {:sc, {_tk, :add, ["x"]}} = MinidoteApi.validate_update(set_add_update(key, "x"))
    end

    test "invalid when operation not accepted by CRDT" do
      key = ec_key("ctr", :counter_pn_ob)
      assert :invalid = MinidoteApi.validate_update({key, :add, [1]})
    end

    test "invalid when key itself invalid" do
      bad_key = {"bad", :fake, "b"}
      assert :invalid = MinidoteApi.validate_update({bad_key, :increment, []})
    end
  end

  # ---------------------------------------------------------------------------
  #  validate_updates/1
  # ---------------------------------------------------------------------------

  describe "validate_updates/1 (2)" do
    test "homogeneous EC list with mixed CRDT types succeeds" do
      k1 = ec_key("ctr1", :counter_pn_ob)
      k2 = ec_key("set1", :set_dw_sb)
      k3 = ec_key("reg1", :register_mv_ob)

      updates = [
        ctr_inc_update(k1),
        set_add_update(k2, 99),
        reg_set_update(k3, "val")
      ]

      {:ec, t_updates} = MinidoteApi.validate_updates(updates)

      # order preserved?
      [u1, u2, u3] = t_updates
      assert match?({{_, Counter_PN_OB, _}, :increment, []}, u1)
      assert match?({{_, Set_DW_SB, _}, :add, [99]}, u2)
      assert match?({{_, Register_MV_OB, _}, :set, ["val"]}, u3)
    end

    test "homogeneous SC list works as well" do
      k1 = sc_key("ctr2", :counter_pn_ob)
      k2 = sc_key("set2", :set_aw_ob)
      {:sc, _} =
        MinidoteApi.validate_updates([ctr_inc_update(k1), set_add_update(k2, :a)])
    end

    test "returns :empty for []" do
      assert :empty = MinidoteApi.validate_updates([])
    end

    test "rejects list with mixed key-spaces" do
      m = MinidoteApi.validate_updates([
        ctr_inc_update(ec_key("x", :counter_pn_ob)),
        ctr_inc_update(sc_key("y", :counter_pn_ob))
      ])

      assert :invalid = m
    end

    test "rejects when any constituent update is invalid" do
      bad = {ec_key("x", :set_aw_ob), :bogus_op, []}
      good = ctr_inc_update(ec_key("ok", :counter_pn_ob))

      assert :invalid = MinidoteApi.validate_updates([good, bad])
    end
  end
end
