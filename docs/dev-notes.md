# Dev Notes

## TODO: Collapse migrations

The Fly deployment (`rinshan.fly.dev`) is a dev prototype with disposable data.
`priv/repo/migrations` contains incremental development migrations, including
`20261230230653_move_rulesets_to_constants.exs` (converts `ruleset_id` to
`ruleset`, drops `rulesets`). A deploy runs all pending migrations via
`/app/bin/migrate`.

Replace `priv/repo/migrations` with one initial migration for the current schema
(`players`, `leaderboards` with `ruleset`, `games`, `scores`). Reset local and
Fly databases, then re-run `mix run priv/repo/seeds.exs`.

- Existing data is discarded, including on Fly. Confirm nothing needs preserving
  first.
- Deploying a fresh `create` migration without resetting the Fly DB will fail.

## TODO: Compute/validate score totals when recording a game

`Records.record_game` currently trusts caller-supplied `points`, `uma`, and
`plus_minus_tenths`. Compute final score in-app from the leaderboard ruleset and
at minimum validate consistency (e.g. sum of final scores / leftover points).

## API

`POST /api/leaderboards/:leaderboard_slug/games` requires `Authorization: Bearer
$RINSHAN_API_TOKEN`. `rounds` must be `1` (East-only) or `2` (East-South), and
`player_count` must be `3` (sanma) or `4` (yonma), matching the number of scores,
with unique players per game. Each score requires an integer `plus_minus_tenths`.
Score `seat` must be one of `east`, `south`, `west`, or `north` when provided.
Players are matched by `discord_uid` first; fallback by `discord_id` when a
`discord_uid` was supplied only matches players with no `discord_uid` yet. If a
concurrent request inserts the same player first (unique index violation), the
game transaction rolls back and retries up to 3 times, reusing the winner.
