defmodule Rinshan.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      RinshanWeb.Telemetry,
      Rinshan.Repo,
      {DNSCluster, query: Application.get_env(:rinshan, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Rinshan.PubSub},
      {Oban, Application.fetch_env!(:rinshan, Oban)},
      Rinshan.Records.Sheets.ImportBootTick,
      # Start a worker by calling: Rinshan.Worker.start_link(arg)
      # {Rinshan.Worker, arg},
      # Start to serve requests, typically the last entry
      RinshanWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Rinshan.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    RinshanWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
