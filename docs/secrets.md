# Secrets

Values live in the write-only secret stores below, never in the repository.

| Name | Location | Description |
| --- | --- | --- |
| `SECRET_KEY_BASE` | Fly (`rinshan`) | Phoenix cookie/session signing key |
| `DATABASE_URL` | Fly (`rinshan`) | Postgres connection string (Neon) |
| `RINSHAN_API_TOKEN` | Fly (`rinshan`), GitHub repository secret | Bearer token accepted by the game-submission API; the "Nightly import" workflow's copy (must match) triggers `/api/imports` |
| `DISCORD_CLIENT_ID` | Fly (`rinshan`) | Discord OAuth app public identifier for web sign-in |
| `DISCORD_CLIENT_SECRET` | Fly (`rinshan`) | Discord OAuth app secret, exchanged for the login code |
| `GOOGLE_SERVICE_ACCOUNT_JSON` | Fly (`rinshan`) | GCP service account JSON used to read the leaderboard Sheets |
| `CLUB_ADMIN_DISCORD_UIDS` | Fly (`rinshan`) | Comma-separated Discord snowflakes granted club-admin rights; empty grants nobody |
| `FLY_API_TOKEN` | GitHub repository secret | Fly token used by the "CI" workflow's deploy job |

## Local Secrets

`GOOGLE_SERVICE_ACCOUNT_JSON` or a local config/google_api_keys/service_account.json file is needed to run imports from google sheets.
`DISCORD_CLIENT_ID` is provided in mise.toml and is OK to check in, `DISCORD_CLIENT_SECRET` should be provided similarly in a gitignored mise.local.toml and should never be in the repository.
