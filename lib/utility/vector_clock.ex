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
    Enum.all?(map1, fn {pid, c1} ->
      c1 <= Map.get(map2, pid, 0)
    end)
  end

  def merge(%VectorClock{v: map1}, %VectorClock{v: map2}) do
    %VectorClock{v: Map.merge(map1, map2, fn _k, v1, v2 -> max(v1, v2) end)}
  end

  def equal?(%VectorClock{} = v1, %VectorClock{} = v2) do
    v1 == v2
  end

end
