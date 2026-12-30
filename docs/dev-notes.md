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
