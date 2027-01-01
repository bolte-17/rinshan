import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/rinshan start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :rinshan, RinshanWeb.Endpoint, server: true
end

if token = System.get_env("RINSHAN_API_TOKEN") do
  config :rinshan, :api_auth, token: token
end

# Discord OAuth login: unset credentials hide the sign-in UI and make the
# endpoints refuse the flow. Register the matching redirect URIs and set
# prod secrets per docs/secrets.md; dev reads whatever the shell exports.
# Guarded to dev/prod so `mix test` keeps its config/test.exs dummies.
if config_env() in [:dev, :prod] do
  config :rinshan, :discord_oauth,
    client_id: System.get_env("DISCORD_CLIENT_ID"),
    client_secret: System.get_env("DISCORD_CLIENT_SECRET")
end

# Club admins are identified by their Discord snowflake, kept out of the
# repository entirely: an empty list (the default) grants nobody. A malformed
# entry fails fast at boot rather than silently dropping privileges.
if config_env() in [:dev, :prod] do
  admin_uids =
    System.get_env("CLUB_ADMIN_DISCORD_UIDS", "")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.map(fn raw ->
      case Integer.parse(raw) do
        {uid, ""} -> uid
        _ -> raise "CLUB_ADMIN_DISCORD_UIDS must be comma-separated integers, got: #{raw}"
      end
    end)

  config :rinshan, :club_admin_uids, admin_uids
end

# Google Sheets credentials: GOOGLE_SERVICE_ACCOUNT_JSON (the Fly secret in
# prod) takes priority; dev additionally falls back to a gitignored key file.
# With neither, GSS boots unconfigured and ImportWorker cancels jobs with a
# pointer instead of reporting empty successes.
if config_env() in [:dev, :prod] do
  dev_key_file = Path.expand("google_api_keys/service_account.json", __DIR__)

  cond do
    json = System.get_env("GOOGLE_SERVICE_ACCOUNT_JSON") ->
      config :elixir_google_spreadsheets, json: json

    config_env() == :dev and File.exists?(dev_key_file) ->
      config :elixir_google_spreadsheets, json: File.read!(dev_key_file)

    true ->
      :ok
  end
end

config :rinshan, RinshanWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :rinshan, RinshanWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/rinshan_web/router\.ex$"E,
        ~r"lib/rinshan_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :rinshan, Rinshan.Repo,
    ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :rinshan, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :rinshan, RinshanWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :rinshan, RinshanWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :rinshan, RinshanWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
