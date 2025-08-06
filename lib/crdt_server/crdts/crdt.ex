defmodule Crdts.CRDT do
  @moduledoc """
  Documentation for `CRDT`.

  This module defines types, callbacks for behaviours and the functions that use them.
  It ensures only valid CRDTs are created.
  New updates are created by local downstream operations and upon being received applied as updates.
  The require_state_downstream callback states if the crdt's local state is needed to create the downstream effect / update or not.

  Naming pattern for CRDTs: <type>_<semantics>_<OB|SB>

  CRDT provided:
  Counter_PN_OP: PN-Counter aka Positive Negative Counter
  Set_AW_OP: Add-wins set, to be completed, see ex6
  """

# ToDo: Improve type spec
alias Crdts.Counter_PN_SB
alias Crdts.Counter_PN_OB
alias Crdts.Set_DW_SB
alias Crdts.Set_AW_OB
alias Crdts.Set_TP_Exp_SB
alias Crdts.Register_MV_OB
alias Crdts.Map_OR_OB


  @type crdt_atom_type :: :counter_pn_ob
    | :counter_pn_sb
    | :set_dw_sb
    | :set_aw_ob
    | :set_tp_exp_sb
    | :register_mv_ob
    | :map_or_ob

  @type crdt_type :: Counter_PN_OB
    | Counter_PN_SB
    | Set_DW_SB
    | Set_AW_OB
    | Set_TP_Exp_SB
    | Register_MV_OB
    | Map_OR_OB


  @type crdt :: %Counter_PN_OB{}
    | %Counter_PN_SB{}
    | %Set_DW_SB{}
    | %Set_AW_OB{}
    | %Set_TP_Exp_SB{}
    | %Register_MV_OB{}
    | %Map_OR_OB{}

  @type operation :: atom()
  @type args :: list(term()) | tuple() # type for map
  @type internal_update :: {operation(), args()}

  @type internal_effect :: term()
  @type value :: term()
  @type reason :: term()



  @callback new() :: crdt()
  @callback value(crdt()) :: value()
  @callback downstream(crdt(), internal_update()) :: {:ok, internal_effect()} | {:error, reason()}
  @callback valid_effect?(internal_effect()) :: boolean()
  @callback affect(crdt(), internal_effect()) :: {:ok, crdt()} | {:error, reason()}
  @callback valid_update?(internal_update()) :: boolean()
  @callback require_state_downstream?(internal_update()) :: boolean()

  @callback equal?(crdt(), crdt()) :: boolean()

  # ToDo: Add new types as needed
  defguard is_valid_type?(type)
  when
  (type == Counter_PN_OB)
  or (type == Counter_PN_SB)
  or (type == Set_DW_SB)
  or (type == Set_AW_OB)
  or (type == Set_TP_Exp_SB)
  or (type == Register_MV_OB)
  or (type == Map_OR_OB)

  defguard is_valid_atom_type?(atom)
  when
  (atom == :counter_pn_ob)
  or (atom == :counter_pn_sb)
  or (atom == :set_dw_sb)
  or (atom == :set_aw_ob)
  or (atom == :set_tp_exp_sb)
  or (atom == :register_mv_ob)
  or (atom == :map_or_ob)

  def valid_atom_type(atom) do
    is_valid_atom_type?(atom)
  end

  def crdt_type(atom) do
    case atom do
      :counter_pn_ob -> Counter_PN_OB
      :counter_pn_sb -> Counter_PN_SB
      :set_dw_sb -> Set_DW_SB
      :set_aw_ob -> Set_AW_OB
      :set_tp_exp_sb -> Set_TP_Exp_SB
      :register_mv_ob -> Register_MV_OB
      :map_or_ob -> Map_OR_OB
      _ -> raise "Invalid crdt atom"
    end
  end


  def new(type) when is_valid_type?(type) do
    type.new()
  end

  def value(type, crdt) when is_valid_type?(type) do
    type.value(crdt)
  end

  def downstream(type, crdt, update) when is_valid_type?(type) do
    type.downstream(crdt, update)
  end

  def valid_effect?(type, effect) when is_valid_type?(type) do
    type.valid_effect?(effect)
  end

  def valid_update?(type, update) when is_valid_type?(type) do
    type.valid_update?(update)
  end

  def affect(type, crdt, effect) when is_valid_type?(type) do
    type.affect(crdt, effect)
  end

  def require_state_downstream?(type, update) when is_valid_type?(type) do
    type.require_state_downstream?(update)
  end

  def equal?(type, crdt1, crdt2) when is_valid_type?(type) do
    type.equal?(crdt1, crdt2)
  end

  @spec to_binary(crdt()) :: binary()
  def to_binary(crdt) do
    :erlang.term_to_binary(crdt)
  end

  @spec from_binary(binary()) :: {:ok, crdt()} | {:error, reason()}
  def from_binary(binary) do
    try do
      {:ok, :erlang.binary_to_term(binary)}
    rescue
      _ -> {:error, "Invalid binary format for CRDT"}
    end
  end
end
