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

- Add `create unique_index(:leaderboards, [:name])`: seeds and any future
  re-seed rely on read-then-insert idempotency (`Repo.get_by` on name) with no
  constraint backing it, so concurrent or repeated seeding can duplicate rows.
- Existing data is discarded, including on Fly. Confirm nothing needs preserving
  first.
- Deploying a fresh `create` migration without resetting the Fly DB will fail.

## TODO: Compute/validate score totals when recording a game

`Records.record_game` currently trusts caller-supplied `points`, `uma`, and
`plus_minus_tenths`. Compute final score in-app from the leaderboard ruleset and
at minimum validate consistency (e.g. sum of final scores / leftover points).
`Rinshan.Records.Scoring` (`review/4`, `uma_at/4`, `final_tenths/5`) is the
source of those expectations.

## TODO: Fractional split-uma is unrepresentable in the Score schema

Ruleset uma tables are designed so split-uma tie spans always pool to whole
integer final points (asserted exhaustively in `ScoringTest` for every shipped
table; this is why `wrc_2025` sanma uses `[16, 0, -16]` rather than
`[15, 0, -15]`, even though WRC proper has no sanma rules).

If a future table breaks that invariant — or the deferred floating-uma
tournament rule lands, where a 2/3/4-way tie pools to thirds like -40/3 —
`scores.uma` (integer) cannot store the pooled value faithfully, and the
rounding convention is undecided: a .5 (one decimal), a .3 (tenths, which
`plus_minus_tenths` already represents exactly), or a .33 (hundredths, as
recorded on tournament pages) are all defensible. Until then
`Rinshan.Records.Scoring` reports a `{:fractional_uma, keys, exact}`
discrepancy, importers warn, and `scores.uma` stores the rounded int while
`plus_minus_tenths` stays authoritative for rankings.

Decide the convention (decimal column? uma-in-tenths? largest-remainder
allocation?) before importing any sheet that pools fractionally.

## TODO: Re-audit the `Rinshan.Records.Scoring` public contract

Manual pass over `scoring.ex` before it becomes the validation core for
`record_game`/the API:

* `uma_at/4` placement nullability was inherited from the old private
  `expected_uma` helper, not designed: the catch-all clause returns `nil`
  for genuine unknowns *and* silently swallows junk (`"2"` → `nil`, no
  error). Decide: (a) document nil-tolerant data-adapter semantics and add
  an explicit `nil` clause while raising on non-integer junk, or (b)
  require positive integers and make callers handle their own nils.
  Note the asymmetry vs the `player_count` guards, which raise.
* Re-check that `review/4` result contracts (`nil` expectation => check
  stands down) are what the strict API-validation pass will want; the
  importer deliberately never fails on discrepancies, the API should.
* `order_results` collapses duplicate `player_key`s silently (last wins);
  fine for sheets (dups are rejected downstream by `record_game`) but
  worth a decision once `PerGame` lands.

## TODO: `Sheets.fetch_sheet/2` collapses duplicate header columns

Row maps are built with `Map.new(Enum.zip(keys, row))`, so repeated header
names overwrite each other (last one wins). Harmless for the 2026+
`Games`/`Scores` tabs, but the legacy `Raw Scores` tab has four columns named
`Score` — verified live: 16 headers collapse to 13 keys, keeping only the
4th-place score. Must be made collision-safe (positional suffixes, or let
`PerGame` parse raw `[headers | rows]`) **before** building the PerGame
importer on top of it.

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
