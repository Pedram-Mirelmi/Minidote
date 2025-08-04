defmodule Crdts.Set_AW_OB do
  defstruct adds: MapSet.new(), dels: MapSet.new()
  @behaviour Crdts.CRDT
  alias Crdts.Set_AW_OB

  @type set_element :: term()
  @type unique_id :: Utility.unique_id()
  @type labeled_element :: {unique_id, term()}

  @type operation :: :add | :del # | :membership
  @type args :: [set_element()]
  @type internal_update :: {operation(), args()}

  @type internal_effect :: {:add, [labeled_element()]} | {:del, [labeled_element()]}

  @type value() :: MapSet.t(set_element())

  @impl true
  def new() do
    %Set_AW_OB{}
  end

  @impl true
  def value(%Set_AW_OB{adds: adds, dels: dels}) do
    MapSet.difference(adds, dels) |> Enum.into(MapSet.new(), fn {_, elem} -> elem end)
  end

  @impl true
  def downstream(%Set_AW_OB{adds: adds, dels: dels}, {:add, [elem]}) do
    {:ok, {:add, {Utility.generate_unique_id(), elem}}}
  end

  @impl true
  def downstream(%Set_AW_OB{adds: adds, dels: dels}, {:del, [elem]}) do
    matching_elements = MapSet.filter(adds, fn {_id, el} -> el == elem end)
    {:ok, {:del, matching_elements}}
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
      {:add, {{{node, uuid4}, integer}, _elem}} when is_atom(node) and is_binary(uuid4) and is_integer(integer) -> true
      {:del, matching_elements} ->
        Enum.all?(matching_elements, fn elem ->
          case elem do
            {{{node, uuid4}, integer}, _elem} when is_atom(node) and is_binary(uuid4) and is_integer(integer) -> true
            _other -> false
          end
        end)
      _ -> false
    end
  end

  @impl true
  def affect(%Set_AW_OB{adds: adds, dels: dels}, {:add, {id, elem}}) do
    new_adds = MapSet.put(adds, {id, elem})
    {:ok, %Set_AW_OB{adds: new_adds, dels: dels}}
  end

  @impl true
  def affect(%Set_AW_OB{adds: adds, dels: dels}, {:del, matching_elements}) do
    new_dels = MapSet.union(dels, matching_elements)
    {:ok, %Set_AW_OB{adds: adds, dels: new_dels}}
  end

  @impl true
  def equal?(%Set_AW_OB{} = s1, %Set_AW_OB{} = s2) do
    s1.adds == s2.adds and s1.dels == s2.dels
  end

  @impl true
  def require_state_downstream?(_internal_update) do
    true
  end
end
