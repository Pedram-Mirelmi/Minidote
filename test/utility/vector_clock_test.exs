defmodule Utility.VectorClockTest do
  use ExUnit.Case, async: false
  alias Utility.VectorClock

  # wrote by ChatGPT

  describe "VectorClock basic operations" do
    setup do
      %{pid1: :a, pid2: :b}
    end

    test "new clock is empty" do
      assert %VectorClock{v: %{}} = VectorClock.new()
    end

    test "add_process adds new process", %{pid1: p1} do
      vc = VectorClock.new() |> VectorClock.add_process(p1)
      assert VectorClock.get(vc, p1) == 0
    end

    test "add_process is idempotent", %{pid1: p1} do
      vc1 = VectorClock.new() |> VectorClock.add_process(p1)
      vc2 = VectorClock.add_process(vc1, p1)
      assert vc1 == vc2
    end

    test "increment updates process counter", %{pid1: p1} do
      vc = VectorClock.new() |> VectorClock.add_process(p1)
      vc = VectorClock.increment(vc, p1)
      assert VectorClock.get(vc, p1) == 1
    end

    test "increment without adding process first", %{pid2: p2} do
      vc = VectorClock.new() |> VectorClock.increment(p2)
      assert VectorClock.get(vc, p2) == 1
    end

    test "get returns 0 for non-existent process without adding", %{pid2: p2} do
      vc = VectorClock.new()
      assert VectorClock.get(vc, p2) == 0
    end
  end

  describe "leq/2 (less than or equal)" do
    test "empty clocks are equal" do
      assert VectorClock.leq(VectorClock.new(), VectorClock.new()) == true
    end

    test "one clock dominates the other" do
      vc1 =
        VectorClock.new()
        |> VectorClock.add_process(:a)
        |> VectorClock.increment(:a)

      vc2 =
        vc1
        |> VectorClock.increment(:a)

      assert VectorClock.leq(vc1, vc2)
      refute VectorClock.leq(vc2, vc1)
    end

    test "non-overlapping processes are treated as 0" do
      vc1 = VectorClock.new() |> VectorClock.add_process(:a) |> VectorClock.increment(:a)
      vc2 = VectorClock.new() |> VectorClock.add_process(:b) |> VectorClock.increment(:b)

      assert VectorClock.leq(vc1, vc2) == false
      assert VectorClock.leq(vc2, vc1) == false
    end

    test "leq is reflexive and handles superset" do
      vc1 =
        VectorClock.new()
        |> VectorClock.add_process(:a)
        |> VectorClock.increment(:a)
        |> VectorClock.add_process(:b)
        |> VectorClock.increment(:b)

      vc2 = vc1 |> VectorClock.increment(:b)
      assert VectorClock.leq(vc1, vc2)
    end
  end

  describe "merge/2" do
    test "merging combines maximums" do
      vc1 =
        VectorClock.new()
        |> VectorClock.increment(:a)
        |> VectorClock.increment(:a) # a = 2

      vc2 =
        VectorClock.new()
        |> VectorClock.increment(:a)
        |> VectorClock.increment(:b) # a = 1, b = 1

      merged = VectorClock.merge(vc1, vc2)

      assert VectorClock.get(merged, :a) == 2
      assert VectorClock.get(merged, :b) == 1
    end

    test "merging with empty clock keeps all values" do
      vc = VectorClock.new() |> VectorClock.increment(:a)
      merged = VectorClock.merge(vc, VectorClock.new())
      assert merged == vc
    end
  end
end
