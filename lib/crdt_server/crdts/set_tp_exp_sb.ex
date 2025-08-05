defmodule Crdts.Set_TP_Exp_SB do
  defstruct adds: MapSet.new(), dels: MapSet.new()
  @behaviour Crdts.CRDT
  alias Minidote.Types
  alias Crdts.Set_TP_Exp_SB

  @type set_element :: term()
  @type unique_id :: Types.unique_id()
  @type labeled_element :: {unique_id(), term()}

  @type operation :: :add | :del # | :membership
  @type args :: [set_element()]
  @type internal_update :: {operation(), args()}

  @type internal_effect :: %{adds: MapSet.t(), dels: MapSet.t()}

  @type value() :: MapSet.t(set_element())

  @impl true
  def new() do
    %Set_TP_Exp_SB{}
  end

  @impl true
  def value(%Set_TP_Exp_SB{adds: adds, dels: dels}) do
    MapSet.difference(adds, dels) |> Enum.into(MapSet.new(), fn {_, elem} -> elem end)
  end

  @impl true
  def downstream(%Set_TP_Exp_SB{adds: adds, dels: dels}, {:add, [element]}) do
    new_adds = MapSet.put(adds, {Utility.generate_unique_id(), element})
    {:ok, %{adds: new_adds, dels: dels}}
  end

  @impl true
  def downstream(%Set_TP_Exp_SB{adds: adds, dels: dels}, {:del, [element]}) do
    matching_elements = MapSet.filter(adds, fn {_id, elem} -> elem == element end)
    new_dels = MapSet.union(dels, matching_elements)
    {:ok, %{adds: adds, dels: new_dels}}
  end

  @impl true
  def valid_update?(internal_update) do
    case internal_update do
      {:add, [_elem]} -> true
      {:del, [_elem]} -> true
      _other -> false
    end
  end

  @impl true
  def valid_effect?(internal_effect) do
    case internal_effect do
      %{adds: %MapSet{} = adds, dels: %MapSet{} = dels} ->
        Enum.all?(adds, fn x ->
          case x do
            {{{node, uuid4}, integer}, _elem} when is_atom(node) and is_binary(uuid4) and is_integer(integer) -> true
            _other -> false
          end
        end)
        and
        Enum.all?(dels, fn x ->
          case x do
            {{{node, uuid4}, integer}, _elem} when is_atom(node) and is_binary(uuid4) and is_integer(integer) -> true
            _other -> false
          end
        end)
      _other ->
        false
    end
  end

  @impl true
  def affect(%Set_TP_Exp_SB{adds: adds, dels: dels}, %{adds: eff_adds, dels: eff_dels}) do
    new_adds = MapSet.union(adds, eff_adds)
    new_dels = MapSet.union(dels, eff_dels)
    {:ok, %Set_TP_Exp_SB{adds: new_adds, dels: new_dels}}
  end

  @impl true
  def equal?(%Set_TP_Exp_SB{} = s1, %Set_TP_Exp_SB{} = s2) do
    s1.adds == s2.adds and s1.dels == s2.dels
  end

  @impl true
  def require_state_downstream?(_internal_update) do
    true
  end

end
