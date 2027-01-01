# Rinshan

Records site for [Queen City Riichi](https://qcriichi.com), the Cincinnati riichi
mahjong club. Live at <https://rinshan.fly.dev>.

Phoenix 1.8 / LiveView on Postgres. Game data is imported from the club's
Google Sheets registries; per-table-size (四 yonma / 三 sanma) OpenSkill ratings
are computed from recorded games. Public pages cover leaderboards and player
profiles; players can sign in with Discord.

## Prerequisites

- [mise](https://mise.jdx.dev) — pinned in `.tool-versions` (currently Erlang
  29.1.2, Elixir 1.20.5, PostgreSQL 18.1). Make sure `mise activate` is set up
  in your shell so `mix` resolves to the pinned toolchain.
- A reachable PostgreSQL. The app expects user `postgres` / password `example`
  on `localhost:5432` (see `config/dev.exs` / `config/test.exs`; adjust if that
  doesn't match your machine).

## First run

```sh
git clone git@github.com:bolte-17/rinshan.git
cd rinshan
mise install
mix setup        # deps.get, createdb, migrate, seeds, assets
mix phx.server   # http://localhost:4000
```

`mix setup` seeds the eight leaderboard rows (club/friendly boards, 2024–2027)
but no players or games — those come from the Sheets import below.

## Optional local credentials

The app is fully browsable without any of these; each feature hides itself or
degrades cleanly when unconfigured.

### Google Sheets import

For `mix rinshan.import_sheets` (and the periodic Oban import tick) to read the
club's registries, provide a service account JSON that has view access to the
spreadsheets. Either:

- `config/google_api_keys/service_account.json` (gitignored), or
- the `GOOGLE_SERVICE_ACCOUNT_JSON` environment variable (wins over the file).

Without credentials, import jobs cancel early with a pointer to the setup docs
instead of reporting empty successes.

### Discord sign-in

Create `mise.local.toml` (gitignored — it holds your secret; `mise.toml` ships
the public client ID):

```toml
[env]
DISCORD_CLIENT_SECRET = "your-app-secret"
```

Logins resolve to existing players only.

## Day-to-day

```sh
mix test                       # the suite
mix precommit                  # compile --warnings-as-errors, deps.unlock
                               # --unused, format, test — run before pushing
mix rinshan.refresh_ratings    # manual OpenSkill recompute
```

## Layout & further reading

- `lib/rinshan/` — contexts: `Records` (schema, game recording, Sheets
  import under `records/sheets/`), `Records.Scoring`, `Records.Ratings`,
  `Discord` (OAuth client)
- `lib/rinshan_web/` — router, LiveViews (`leaderboard_live`, `player_live`),
  controllers, shared UI components (`components/`)
- [`docs/secrets.md`](docs/secrets.md) — inventory of every runtime secret and
  where it lives
- [`docs/dev-notes.md`](docs/dev-notes.md) — design decisions, quirks, and
  parked ideas; read before nontrivial changes

## Deployment

Pushing to `main` triggers the GitHub Actions workflow
(`.github/workflows/fly-deploy.yml`), which builds the release image and
deploys to the `rinshan` Fly app. Fly's own GitHub auto-deploy is disabled —
the workflow is the only deploy path. Production secrets (`DATABASE_URL`,
`SECRET_KEY_BASE`, `RINSHAN_API_TOKEN`, `GOOGLE_SERVICE_ACCOUNT_JSON`,
`DISCORD_CLIENT_*`) live in `flyctl secrets`; see `docs/secrets.md`.
