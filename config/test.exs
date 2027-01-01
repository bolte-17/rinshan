import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :rinshan, Rinshan.Repo,
  username: "postgres",
  password: "example",
  hostname: "localhost",
  database: "rinshan_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# Manual testing mode: jobs are inserted for assertions and executed via
# Oban.Testing.perform_job/2 instead of being drained by live queues.
config :rinshan, Oban, testing: :manual, queues: false, plugins: false

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :rinshan, RinshanWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "CgbFDmGxqB7yBGrnCNgVRQm4ND/ksEyKxhy/JblDWkqKbrBBJg2SBD7ZUj1mu66t",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

config :rinshan, :api_auth, token: "test-api-token"

# Discord OAuth dummies; tests stub the HTTP layer via :req_opts adapter.
config :rinshan, :discord_oauth,
  client_id: "test-client-id",
  client_secret: "test-client-secret"

# Synthetic club-admin snowflakes; real ones never leave the secret store.
config :rinshan, :club_admin_uids, [101, 102]
