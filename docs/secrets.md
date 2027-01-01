# Secrets

Values live in the write-only secret stores below, never in the repository.

| Name | Location | Description |
| --- | --- | --- |
| `SECRET_KEY_BASE` | Fly (`rinshan`) | Phoenix cookie/session signing key |
| `DATABASE_URL` | Fly (`rinshan`) | Postgres connection string (Neon) |
| `RINSHAN_API_TOKEN` | Fly (`rinshan`) | Bearer token accepted by the game-submission API |
| `GOOGLE_SERVICE_ACCOUNT_JSON` | Fly (`rinshan`) | GCP service account JSON used to read the leaderboard Sheets |
| `FLY_API_TOKEN` | GitHub repository secret | Fly token used by the "Fly Deploy" workflow |
