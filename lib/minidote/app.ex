defmodule Minidote.App do
  use Application
  require Logger

  def start(_type, _args) do
    Logger.info("Started Minidote application on node #{inspect(node())}")
    if node() == :"nonode@nohost" do
      Logger.warning("Starting Minidote on a non-node host, setting node name to manager@localhost")
      {:ok, _pid} = Node.start(:manager@localhost)
    end
    Raft.Util.start()

    Minidote.MinidoteSup.start_link()
  end


end
