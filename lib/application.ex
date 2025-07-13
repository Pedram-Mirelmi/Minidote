defmodule Minidote.Application do
  use Application
  require Logger

  def start(_type, _args) do
    Logger.info("Started application")
    # :pg.start_link()


    {:ok, self()}
  end

end
