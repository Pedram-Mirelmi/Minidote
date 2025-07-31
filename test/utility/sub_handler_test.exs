defmodule Utility.SubHandlerTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO
  import ExUnit.CaptureLog
  require Logger
  alias Utility.SubHandler

  # wrote by ChatGPT

  # @moduletag :skip

  setup do
    # Initializing a new subscription handler before each test.
    handler = SubHandler.new()
    {:ok, handler: handler}
  end

  describe "new/0" do
    test "creates a new handler with no topics", %{handler: handler} do
      assert handler.topics_subs == %{}
    end
  end

  describe "add_topic/2" do
    test "adds a new topic to the handler", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      assert SubHandler.contains_topic?(handler, "topic1")
    end

    test "does not add duplicate topics", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      handler = SubHandler.add_topic(handler, "topic1")
      assert MapSet.size(handler.topics_subs["topic1"]) == 0
    end
  end

  describe "contains_topic?/2" do
    test "returns true when the topic exists", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      assert SubHandler.contains_topic?(handler, "topic1") == true
    end

    test "returns false when the topic does not exist", %{handler: handler} do
      assert SubHandler.contains_topic?(handler, "non_existent_topic") == false
    end
  end

  describe "add_subscription/3" do
    test "adds a subscription to an existing topic", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      subscription = {:fn, fn msg -> IO.inspect(msg) end}
      handler = SubHandler.add_subscription(handler, subscription, "topic1")
      assert MapSet.size(handler.topics_subs["topic1"]) == 1
    end

    test "adds multiple subscriptions to a topic", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")

      subscription1 = {:fn, fn msg -> IO.inspect(msg) end}
      subscription2 = {:gen, self()}

      handler = SubHandler.add_subscription(handler, subscription1, "topic1")
      handler = SubHandler.add_subscription(handler, subscription2, "topic1")

      assert MapSet.size(handler.topics_subs["topic1"]) == 2
    end

    test "adds a subscription to a non-existing topic", %{handler: handler} do
      subscription = {:fn, fn msg -> IO.inspect(msg) end}
      handler = SubHandler.add_subscription(handler, subscription, "non_existent_topic")

      # Topic should be created automatically for non-existing topics
      assert SubHandler.contains_topic?(handler, "non_existent_topic")
      # Logger.debug("#{inspect(handler.topics_subs["non_existent_topic"])}")
      assert MapSet.size(handler.topics_subs["non_existent_topic"]) == 1
    end

    test "does not overwrite existing subscriptions", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      subscription1 = {:fn, fn msg -> IO.inspect(msg) end}
      handler = SubHandler.add_subscription(handler, subscription1, "topic1")
      handler = SubHandler.add_subscription(handler, subscription1, "topic1")

      assert MapSet.size(handler.topics_subs["topic1"]) == 1
    end
  end

  describe "publish/3" do
    test "publishes to a topic with function subscriptions", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      subscription = {:fn, fn msg -> IO.puts("Received: #{msg}") end}
      handler = SubHandler.add_subscription(handler, subscription, "topic1")

      # Use capture_io to check for output
      assert capture_io(fn -> SubHandler.publish(handler, "topic1", "message") end) == "Received: message\n"
    end

    test "publishes to a topic with GenServer subscriptions", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      pid = self()
      subscription = {:gen, pid}
      handler = SubHandler.add_subscription(handler, subscription, "topic1")

      # Check if the GenServer is casted with the message
      assert capture_io(fn -> SubHandler.publish(handler, "topic1", "message") end) == ""
    end

    test "does not publish to a topic with no subscriptions", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      assert capture_io(fn -> SubHandler.publish(handler, "topic1", "message") end) == ""
    end

    test "logs a warning when publishing to a non-existing topic", %{handler: handler} do
      assert capture_log(fn -> SubHandler.publish(handler, "non_existent_topic", "message") end) =~ "Topic \"non_existent_topic\" not exists to publish"
    end

    test "logs an error when subscription has an invalid pattern", %{handler: handler} do
      handler = SubHandler.add_topic(handler, "topic1")
      invalid_subscription = {:invalid, self()}
      handler = SubHandler.add_subscription(handler, invalid_subscription, "topic1")

      assert capture_log(fn -> SubHandler.publish(handler, "topic1", "message") end) =~ "Invalid pattern of sub in the beb!"
    end
  end
end
