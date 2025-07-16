defmodule Utility.VectorClockTest do
  use ExUnit.Case, async: true
  alias Utility.VectorClock

  # @moduletag :skip

  @pid1 self()
  @pid2 spawn(fn -> :ok end)
  @pid3 spawn(fn -> :ok end)

  describe "new/0" do
    test "creates an empty vector clock" do
      vc = VectorClock.new()
      assert vc.v == %{}
    end
  end

  describe "add_process/2" do
    test "adds a process to the vector clock" do
      vc = VectorClock.new()
      vc = VectorClock.add_process(vc, @pid1)
      assert Map.has_key?(vc.v, @pid1)
      assert vc.v[@pid1] == 0
    end

    test "does not add an already existing process" do
      vc = VectorClock.new()
      vc = VectorClock.add_process(vc, @pid1)
      vc = VectorClock.add_process(vc, @pid1)
      assert vc.v[@pid1] == 0
    end
  end

  describe "increment/2" do
    test "increments the event count for a process" do
      vc = VectorClock.new()
      vc = VectorClock.add_process(vc, @pid1)
      vc = VectorClock.increment(vc, @pid1)
      assert vc.v[@pid1] == 1
    end

    test "increments multiple times" do
      vc = VectorClock.new()
      vc = VectorClock.add_process(vc, @pid1)
      vc = VectorClock.increment(vc, @pid1)
      vc = VectorClock.increment(vc, @pid1)
      assert vc.v[@pid1] == 2
    end

    test "increments event count for multiple processes" do
      vc = VectorClock.new()
      vc = VectorClock.add_process(vc, @pid1)
      vc = VectorClock.add_process(vc, @pid2)
      vc = VectorClock.increment(vc, @pid1)
      vc = VectorClock.increment(vc, @pid2)
      assert vc.v[@pid1] == 1
      assert vc.v[@pid2] == 1
    end
  end

  describe "get/2" do
    test "retrieves the event count for a process" do
      vc = VectorClock.new()
      vc = VectorClock.add_process(vc, @pid1)
      vc = VectorClock.increment(vc, @pid1)
      assert VectorClock.get(vc, @pid1) == 1
    end

    test "returns 0 if the process doesn't exist" do
      vc = VectorClock.new()
      assert VectorClock.get(vc, @pid1) == 0
    end
  end

  describe "leq/2" do
    test "returns true if one vector clock is less than or equal to another" do
      vc1 = VectorClock.new() |> VectorClock.add_process(@pid1) |> VectorClock.increment(@pid1)
      vc2 = VectorClock.new() |> VectorClock.add_process(@pid1) |> VectorClock.increment(@pid1)
      assert VectorClock.leq(vc1, vc2)
    end

    test "returns false if one vector clock is not less than or equal to another" do
      vc1 = VectorClock.new() |> VectorClock.add_process(@pid1) |> VectorClock.increment(@pid1)
      vc2 = VectorClock.new() |> VectorClock.add_process(@pid1)
      refute VectorClock.leq(vc1, vc2)
    end
  end

  describe "merge/2" do
    test "merges two vector clocks correctly" do
      vc1 = VectorClock.new() |> VectorClock.add_process(@pid1) |> VectorClock.increment(@pid1)
      vc2 = VectorClock.new() |> VectorClock.add_process(@pid1) |> VectorClock.increment(@pid1) |> VectorClock.increment(@pid1)

      merged = VectorClock.merge(vc1, vc2)

      assert merged.v[@pid1] == 2
    end

    test "merges vector clocks with different processes" do
      vc1 = VectorClock.new() |> VectorClock.add_process(@pid1) |> VectorClock.increment(@pid1)
      vc2 = VectorClock.new() |> VectorClock.add_process(@pid2) |> VectorClock.increment(@pid2)

      merged = VectorClock.merge(vc1, vc2)

      assert merged.v[@pid1] == 1
      assert merged.v[@pid2] == 1
    end
  end
end
