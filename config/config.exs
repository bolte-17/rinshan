# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

# Oban: persistent jobs for OpenSkill rating refreshes (see Rinshan.Records.Ratings)
# No :cron — Sheets import refresh is read-triggered with an external daily
# floor (see the Oban section of docs/dev-notes.md), never a wall-clock tick.
config :rinshan, Oban,
  repo: Rinshan.Repo,
  queues: [ratings: 1, imports: 1],
  pruner: [max_age: {7, :day}]

config :rinshan,
  ecto_repos: [Rinshan.Repo],
  generators: [timestamp_type: :utc_datetime],
  # Club-admin Discord snowflakes; populated at runtime from
  # CLUB_ADMIN_DISCORD_UIDS (see docs/secrets.md). Empty means no admins.
  club_admin_uids: [],
  site: %{
    data: %{
      links: %{
        club_leaderboard_embed_src:
          "https://docs.google.com/spreadsheets/d/e/2PACX-1vTA2BvxvFaaRL68uh_bR1oi8jo2r5FN5ji-QuXWtOSykmbJj9ZvS8HUTpYFaY5setgLeu7au5MrOrRj/pubhtml?gid=1085436586&amp;single=true&amp;widget=true&amp;headers=false",
        friendly_leaderboard_embed_src:
          "https://docs.google.com/spreadsheets/d/e/2PACX-1vTYs-TaLGTZ0EAOYUJwFiMKymJ2DibcfCM9Y-YeXMeWq2pKA6En7y5DrnJa0k5hlLGfJngiExLa6SUQ/pubhtml?gid=1085436586&amp;single=true&amp;widget=true&amp;headers=false",
        calendar_embed_src:
          "https://calendar.google.com/calendar/embed?height=350&wkst=1&ctz=America%2FNew_York&mode=AGENDA&title=Queen%20City%20Riichi%20Events&src=cXVlZW5jaXR5cmlpY2hpQGdtYWlsLmNvbQ&color=%233F51B5"
      },
      socials: %{
        discord: %{
          url: "https://discord.gg/2f5EpV6fjr",
          icon: "fa-brands fa-discord"
        },
        instagram: %{
          url: "https://www.instagram.com/QueenCityRiichi/",
          icon: "fa-brands fa-instagram"
        },
        github: %{
          url: "https://github.com/Queen-City-Riichi",
          icon: "fa-brands fa-github"
        },
        email: %{
          url: "mailto:queencityriichi@gmail.com",
          icon: "fa-solid fa-envelope"
        }
      }
    }
  }

# Configure the endpoint
config :rinshan, RinshanWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: RinshanWeb.ErrorHTML, json: RinshanWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Rinshan.PubSub,
  live_view: [signing_salt: "cUM4Cn1y"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  rinshan: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  rinshan: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Markdown templates (see: https://elixirforum.com/t/heex-inside-of-standalone-markdown-templates-a-guide/69288)
config :phoenix, :template_engines, md: RinshanWeb.MdEngine

config :elixir, :time_zone_database, Tz.TimeZoneDatabase

config :elixir_google_spreadsheets, :client,
  request_workers: 50,
  max_demand: 100,
  max_interval: :timer.minutes(1),
  interval: 100,
  result_timeout: :timer.minutes(10),
  # See Finch request options
  request_opts: []

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
