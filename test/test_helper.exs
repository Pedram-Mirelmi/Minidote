import Logger

System.cmd("epmd", ["-daemon"])
:timer.sleep(50)          # give it a beat


# start the current node as a manager
:ok = LocalCluster.start()

# start application tree manually
Application.ensure_all_started(:minidote)

# run all tests!
ExUnit.start(seed: 0)

# NOW re-configure Logger
Logger.configure(level: :warning)

:logger.set_application_level(:global, :error)

Logger.configure_backend(:console,
  format: "[$level] $metadata: \"$message\"\n\n",
  metadata: [:node, :module, :function, :line]
)


# Code.require_file("support/broadcast_test_helper.ex", __DIR__)
