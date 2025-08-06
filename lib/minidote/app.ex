defmodule Minidote.App do
  use Application
  require Logger

  @moduledoc """
  The `Minidote.App` module is the entry point for the Minidote application.
  It sets the UUID4 seed for current application instance on the current node
  and starts the main supervision tree.
  """

  @spec start(any(), any()) :: :ignore | {:error, any()} | {:ok, pid()}
  def start(_type, _args) do
    Logger.info("Started Minidote application on node #{inspect(node())}")
    Application.put_env(:minidote, :uuid_seed, UUID.uuid4())

    # Raft.Util.start()

    Minidote.MinidoteSup.start_link()
  end


end
