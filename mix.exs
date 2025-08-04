defmodule Minidote.MixProject do
  use Mix.Project

  def project do
    [
      app: :minidote,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      aliases: [
        test: "test --no-start"
      ],
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger, :runtime_tools],
      mod: {Minidote.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:local_cluster, "~> 2.0", only: [:test]},
      {:dialyxir, "~> 1.0", only: [:dev, :test], runtime: false},
      { :uuid, "~> 1.1" },
      { :ra, "~> 2.17" }
      # {:heap, "~> 3.0.0"}
    ]
  end

end
