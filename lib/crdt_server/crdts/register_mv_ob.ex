defmodule Crdts.Register_MV_OB do
  alias Crdts.Register_MV_OB
  alias Utility.VectorClock

  @behaviour Crdts.CRDT

  defstruct values: [], vc: VectorClock.new()

  @type value() :: term()
  @type value_pair :: {value(), %VectorClock{}}
  @type operation :: :set
  @type args :: [value()]
  @type internal_update :: {operation(), args()}

  @type internal_effect :: value_pair()

  @impl true
  def new() do
    %Register_MV_OB{}
  end

  @impl true
  def value(%Register_MV_OB{values: values}) do
    if length(values) > 0 do
      values |> Enum.map(fn {v, _vc} -> v end)
    else
      []
    end
  end

  @impl true
  def downstream(%Register_MV_OB{values: values, vc: vc}, {:set, [value]}) do
    new_vc = VectorClock.increment(vc, Utility.get_node_id())
    {:ok, {value, new_vc}}
  end

  @impl true
  def valid_update?(internal_update) do
    case internal_update do
      {:set, [_value]} -> true
      _other -> false
    end
  end

  @impl true
  def valid_effect?(internal_effect) do
    case internal_effect do
      {value, %VectorClock{}} -> true
      _other -> false
    end
  end

  @impl true
  def affect(%Register_MV_OB{values: values, vc: vc}, {eff_value, eff_vc}) do
    if VectorClock.leq(eff_vc, vc) do
      {:ok, %Register_MV_OB{values: values, vc: vc}}
    else
      new_vc = VectorClock.merge(vc, eff_vc)
      partial_values = Enum.reject(values, fn {_v, c} -> VectorClock.leq(c, eff_vc) end)
      new_values = [{eff_value, eff_vc} | partial_values]
      {:ok, %Register_MV_OB{values: new_values, vc: new_vc}}
    end
  end

  @impl true
  def equal?(%Register_MV_OB{} = r1, %Register_MV_OB{} = r2) do
    r1.vc == r2.vc
    and
    r1.values |> Enum.sort() == r2.values |> Enum.sort()
  end

  @impl true
  def require_state_downstream?(_internal_update) do
    true
  end

end
