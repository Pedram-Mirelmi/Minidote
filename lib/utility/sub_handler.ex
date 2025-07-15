defmodule Utility.SubHandler do
  defstruct topics_subs: %{}

  @type subscription() :: {:fn, fun() | function()} | {:gen, term()}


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
            GenServer.cast(pid, {topic, msg})
          {:fn, f} ->
            f.(msg)
          other ->
            Logger.error("Invalid pattern of sub in the beb! #{inspect(other)}")
        end
      end)
    else
      Logger.warning("Topic #{inspect(topic)} not exists to publish")
    end
  end

end
