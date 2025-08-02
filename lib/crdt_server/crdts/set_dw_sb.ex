defmodule Crdts.Set_DW_SB do
  alias Crdts.Set_DW_SB
  defstruct adds: MapSet.new(), dels: MapSet.new()
  @behaviour Crdts.CRDT

  @type set_element :: term()
  @type operation :: :add | :del # | :membership
  @type args :: [set_element()]
  @type internal_update :: {operation(), args()}

  @type internal_effect :: %{adds: MapSet.t(), dels: MapSet.t()}

  @type value() :: MapSet.t(set_element())


  @impl true
  def new() do
    %Set_DW_SB{}
  end

  @impl true
  def value(%Set_DW_SB{adds: adds, dels: dels}) do
    MapSet.difference(adds, dels)
  end

  @impl true
  def downstream(%Set_DW_SB{adds: adds, dels: dels}, {:add, [element]}) do
    new_adds = MapSet.put(adds, element)
    {:ok, %{adds: new_adds, dels: dels}}
  end

  @impl true
  def downstream(%Set_DW_SB{adds: adds, dels: dels}, {:del, [element]}) do
    new_dels = MapSet.put(dels, element)
    {:ok, %{adds: adds, dels: new_dels}}
  end

  @impl true
  def valid_update?(internal_update) do
    case internal_update do
      {:add, [_term]} -> true
      {:del, [_term]} -> true
      _other -> false
    end
  end

  @impl true
  def valid_effect?(internal_effect) do
    case internal_effect do
      %{adds: %MapSet{}, dels: %MapSet{}} -> true
      _ -> false
    end
  end

  @impl true
  def affect(%Set_DW_SB{adds: adds, dels: dels}, %{adds: eff_adds, dels: eff_dels}) do
    new_adds = MapSet.union(adds, eff_adds)
    new_dels = MapSet.union(dels, eff_dels)
    {:ok, %Set_DW_SB{adds: new_adds, dels: new_dels}}
  end

  @impl true
  def equal?(%Set_DW_SB{} = s1, %Set_DW_SB{} = s2) do
    s1.adds == s2.adds and s1.dels == s2.dels
  end

  @impl true
  def require_state_downstream?(_internal_update) do
    true
  end

end
