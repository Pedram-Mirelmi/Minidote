defmodule Utility.VectorClock do
  @moduledoc """

  Each actual vc is represented as a map of pid -> integer.
  The integer is the number of events that have happened for that pid.
  The map is a sparse representation of the vector clock, so it only
  contains the pids that have been used.

  """
  require Logger
  alias Utility.VectorClock
  defstruct v: %{}

  def new() do
    %VectorClock{}
  end

  def add_process(%VectorClock{v: map} = vc, p) do
    if not Map.has_key?(map, p) do
      %VectorClock{v: map |> Map.put(p, 0)}
    else
      Logger.warning("Added already existing process to vc")
      vc
    end

  end

  def increment(%VectorClock{v: map}, p) do
    if not Map.has_key?(map, p) do
      Logger.warning("Incremented non-existing process #{inspect(p)} in vc")
    end
    %VectorClock{v: map |> Map.update(p, 1, fn value -> value+1 end)}
  end

  def get(%VectorClock{v: map}, p) do
    value = map |> Map.get(p)
    if value == nil do
      Logger.warning("Non-existing process was searched in vc")
      0
    else
      value
    end
  end

  # @spec leq(t(), t()) :: boolean()
  def leq(%VectorClock{v: map1}, %VectorClock{v: map2}) do
    # ── 1 ▸ quick fail: vc2 “knows” strictly more pids than vc1 ───────────
    if map_size(map2) > map_size(map1) do
      false
    else
      # ── 2 ▸ single pass over vc1 ────────────────────────────────────────
      Enum.reduce_while(map1, true, fn {pid, c1}, _acc ->
        case map2 do
          # pid exists in vc2 *and* c1 ≤ c2  → keep scanning
          %{^pid => c2} when c1 <= c2 -> {:cont, true}
          # pid missing in vc2  OR  counter larger → early exit
          _ -> {:halt, false}
        end
      end)
    end
  end

  def merge(%VectorClock{v: map1}, %VectorClock{v: map2}) do
    %VectorClock{v: Map.merge(map1, map2, fn _k, v1, v2 -> max(v1, v2) end)}
  end

end
