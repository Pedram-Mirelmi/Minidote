defmodule Utility.VectorClock do
  @moduledoc """

  Each actual vc is represented as a map of pid -> integer.
  The integer is the number of events that have happened for that pid.
  The map is a sparse representation of the vector clock, so it only
  contains the pids that have been used.

  """

  def new() do
    Map.new()
  end

  def increment(vc, p), do: vc |> Map.update(p, 1, &(&1 + 1))

  def get(vc, p), do: vc |> Map.get(p)

  def leq(vc1, vc2) do
    Stream.map(Map.keys(vc1), &(Map.get(vc1, &1) <= Map.get(vc2, &1)))
      |> Enum.all?(&(&1))
  end

  def merge(vc1, vc2) do
    Map.merge(vc1, vc2, fn _k, v1, v2 -> max(v1, v2) end)
  end

end
