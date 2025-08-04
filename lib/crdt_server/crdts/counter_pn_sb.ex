defmodule Crdts.Counter_PN_SB do
  alias Crdts.Counter_PN_SB
  @behaviour Crdts.CRDT
  defstruct incs: %{}, decs: %{}

  @type operation :: :increment | :decrement | :increment_by | :decrement_by
  @type args :: [integer()]
  @type internal_update :: {operation(), args()}
  @type external_update :: {Minidote.Types.key(), operation(), args()}

  @type internal_effect :: %{incs: map(), decs: map()}
  @type external_effect :: {Minidote.Types.key(), internal_effect()}
  @type value :: integer()

  @impl true
  def new() do
    %Counter_PN_SB{}
  end

  @impl true
  def value(%Counter_PN_SB{incs: incs, decs: decs }) do
    inc_sum = Map.values(incs) |> Enum.sum()
    dec_sum = Map.values(decs) |> Enum.sum()
    inc_sum - dec_sum
  end

  @impl true
  def downstream(%Counter_PN_SB{incs: incs, decs: decs}, {:increment, []}) do
    {:ok, %{incs: Map.update(incs, Utility.get_node_id(), 1, &(&1 + 1)), decs: decs}}
  end

  def downstream(%Counter_PN_SB{incs: incs, decs: decs}, {:decrement, []}) do
    {:ok, %{incs: incs, decs: Map.update(decs, Utility.get_node_id(), 1, &(&1 + 1))}}
  end

  def downstream(%Counter_PN_SB{incs: incs, decs: decs}, {:increment_by, [by]}) when is_integer(by) do
    {:ok, %{incs: Map.update(incs, Utility.get_node_id(), by, &(&1 + by)), decs: decs}}
  end

  def downstream(%Counter_PN_SB{incs: incs, decs: decs}, {:decrement_by, [by]}) when is_integer(by) do
    {:ok, %{incs: incs, decs: Map.update(decs, Utility.get_node_id(), by, &(&1 + by))}}
  end

  @impl true
  def valid_update?(internal_update) do
    case internal_update do
      {:increment, []} -> true
      {:decrement, []} -> true
      {:increment_by, [by]} when is_integer(by) and by > 0 -> true
      {:decrement_by, [by]} when is_integer(by) and by > 0 -> true
      _other -> false
    end
  end

  @impl true
  def valid_effect?(effect) do
    case effect do
      %{incs: incs, decs: decs} ->
        is_map(incs)
          and
            is_map(decs)
          and
            Enum.all?(incs, fn pair ->
              case pair do
                {{node, uuid}, v} when is_atom(node) and is_binary(uuid) and is_integer(v) -> true # is_atom(k) checks if the key is a node identifier
                _ -> false
              end
            end)
          and
            Enum.all?(decs, fn pair ->
              case pair do
                {{node, uuid}, v} when is_atom(node) and is_binary(uuid) and is_integer(v) -> true # is_atom(k) checks if the key is a node identifier
                _ -> false
              end
            end)
      _ -> false
    end
  end

  @impl true
  def affect(%Counter_PN_SB{incs: incs, decs: decs}, %{incs: eff_incs, decs: eff_decs}) do
    new_incs = Map.merge(incs, eff_incs, fn _k, v1, v2 -> max(v1, v2) end)
    new_decs = Map.merge(decs, eff_decs, fn _k, v1, v2 -> max(v1, v2) end)
    {:ok, %Counter_PN_SB{incs: new_incs, decs: new_decs}}
  end

  @impl true
  def equal?(%Counter_PN_SB{} = c1, %Counter_PN_SB{} = c2) do
    c1.incs == c2.incs and c1.decs == c2.decs
  end

  @impl true
  def require_state_downstream?(_update) do
    true
  end


end
