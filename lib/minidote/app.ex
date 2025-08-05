defmodule Minidote.App do
  use Application
  require Logger

  def start(_type, _args) do
    Logger.info("Started Minidote application on node #{inspect(node())}")
    Application.put_env(:minidote, :uuid_seed, UUID.uuid4())

    Raft.Util.start()

    Minidote.MinidoteSup.start_link()
  end   


end
