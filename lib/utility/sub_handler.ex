defmodule Utility.SubHandler do
  defstruct topics_subs: %{}

  @type topic() :: atom()
  @type subscription() :: {:fn, fun() | function()} | {:gen, pid() | atom()}
  @type t() :: %__MODULE__{topics_subs: %{topic() => MapSet.t(subscription())}}

  require Logger
  alias Utility.SubHandler
  def new() do
    %SubHandler{}
  end

  def add_topic(%SubHandler{topics_subs: top_subs} = handler, new_topic) do
    %SubHandler{handler | topics_subs: Map.put(top_subs, new_topic, MapSet.new()) }
  end

  def contains_topic?(%SubHandler{topics_subs: top_subs}, topic) do
    Map.has_key?(top_subs, topic)
  end

  @spec add_subscription(%SubHandler{}, subscription(), term()) :: %SubHandler{}
  def add_subscription(%SubHandler{topics_subs: top_subs} = handler, new_subscription, topic) do
    new_top_subs =
      if contains_topic?(handler, topic) do
        subs = Map.get(top_subs, topic)
        new_subs = MapSet.put(subs, new_subscription)
        Map.put(top_subs, topic, new_subs)
      else
        Map.put(top_subs, topic, MapSet.new([new_subscription]))
      end
    %SubHandler{handler | topics_subs: new_top_subs}
  end

  def publish(%SubHandler{topics_subs: top_subs} = handler, topic, msg) do
    if contains_topic?(handler, topic) do
      subs = Map.get(top_subs, topic)
      Enum.each(subs, fn sub ->
        case sub do
          {:gen, pid} ->
            # Logger.debug("Publishing to GenServer subscription with msg: #{inspect(msg)}, topic: #{inspect(topic)}")
            GenServer.cast(pid, {topic, msg})
          {:fn, f} ->
            # Logger.debug("on node #{inspect(node())} Publishing to function subscription with msg: #{inspect(msg)}")
            # Logger.debug("on node #{inspect(node())} Function: #{inspect(f)}")
            # Logger.debug("++++++++++++++++++on node #{inspect(node())} Publishing to function subscription with msg: #{inspect(msg)}")
            f.(msg)
            # Logger.debug("------------------on node #{inspect(node())} Publishing to function subscription with msg: #{inspect(msg)}")

          other ->
            Logger.error("Invalid pattern of sub in the beb! #{inspect(other)}")
        end
      end)
    else
      Logger.warning("Topic #{inspect(topic)} not exists to publish, node: #{inspect(node())}")
    end
  end

end
