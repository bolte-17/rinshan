# Dev Notes

## OpenSkill Ratings

Each player carries one rating per table size (sanma and yonma are
independent; a rating persists across yearly leaderboards). Internally
this is implemented as a chronological fold
(`Rinshan.Records.Ratings.refresh/2`). Post-game `(mu, sigma)` lives on
`scores.skill_mu`/`skill_sigma`; pre-game rating and per-game deltas are
derived from game order at read time (`rating_history/2`), so no cache
columns exist on `players` yet - add them only if the leaderboard page query
pattern demands it.

Deliberate compromises and known limits:

* **Ties are head-bump broken for rating purposes** (`finish_order/1`), even
  in split-uma games, because the Elixir `openskill` port (1.0.1) has no tie
  support: `PlackettLuce.rate/2` ignores its options and ranks purely by
  list position. If tie-correct math is ever wanted, it must be ported (the
  Python/JS references support explicit `ranks` with duplicates).
* `openskill` 1.0.1 is a port of an older JS release - do **not** cross-check
  numbers against current openskill.me calculators; internal consistency is
  all that is promised.
* The rating fast path (inline stamp in `record_game`) races on simultaneous
  same-player_count inserts by design; the cascade refresh job is the convergence
  mechanism (idempotent, writes only changed rows).
* Backfill/re-pair after manual DB edits with `mix rinshan.refresh_ratings`.
  The boundary-seeded refresh assumes older rows are rated and unchanged; the
  unrated-history precheck falls back to full refresh when that is violated.
* The leaderboard table's Rating column is **board-frozen** (`current_ratings/3`
  with `leaderboard_id:`): each player's value as of their last game on that
  leaderboard, not their global latest - season pages stay stable as the
  overall ratings move on. Game-card deltas always reflect the rating
  history at that point in time.
* Dev database was backfilled 2026-12-31 (477 games / 1738 scores; second run
  updates 0).

## Oban

Added 2026-12-31 for rating cascade jobs (`RefreshWorker`, queue
`:ratings`). **Gated cron tick**: a `*/15 * * * *` crontab entry (`config.exs`)
enqueues `ImportWorker` with `args: %{"gated" => true}`, and the worker
no-ops if a completed `ImportWorker` job already finished within the
current cycle — since the most recent **6pm Eastern**, because records
get keyed 1-6pm and evening players should see that day's entries
(checked against `oban_jobs` itself, pruner keeps 7 days, so no extra
state table exists). `ImportBootTick` (supervision child) also enqueues a
gated tick ~15s after **every boot**, deduplicated within a 60s window.

Why not `0 9 * * *`: the Fly deployment uses scale-to-zero
(`min_machines_running = 0`), the proxy stops a lone idle machine within
a few minutes, and background work is not load — a wall-clock entry would
fire only if some request kept the machine alive exactly at that minute.
Now *any* visitor (even one who bounces immediately) schedules the day's
import, and the durable job row drains on whatever boot follows if the
machine dies first. Zero-traffic days import nothing, consistent with
nothing being read. Ungated `ImportWorker` inserts and the
`mix rinshan.import_sheets` task force immediate runs. The `imports`
queue is concurrency 1, so runs never overlap on a node.

## Migrations (Fly reset note)

Schema is a single initial migration (`InitSchema`) that includes Oban
(`Oban.Migration.up()`, v14). The Fly deployment (`rinshan.fly.dev`) is a dev
prototype with disposable data. Re-deploying after a migration squash requires
resetting the Fly DB (a fresh create migration will fail against an existing DB
with old `schema_migrations`). After reset, run seeds, then
`mix rinshan.import_sheets` (or wait for the gated import tick) and
`mix rinshan.refresh_ratings` only if you bypass the importer.

## Discord sign-in

`GET /auth/discord/new` -> Discord -> `GET /auth/discord/callback` resolves a
player and stores only its id in the session. The snowflake wins; a handle match
is limited to rows that have no `discord_uid` yet and backfills one, so each
first login pins a player permanently and improves import fidelity for free.

No player is created on a failed match, and no access token is stored: identity
is read once. `RinshanWeb.Auth` is both the browser plug (`:current_player` for
controllers) and the LiveView `on_mount` hook, so the assign is uniform.

Deferred to a later round: an `officer` role gating a web game-entry form.

## Club admins

Admin status is `Rinshan.Records.admin?/1` checking
`config :rinshan, :club_admin_uids` against the player's snowflake -- the
single choke point every future management gate should call, so swapping the
source (e.g. to a DB column) later is a one-function diff. The list comes
from the `CLUB_ADMIN_DISCORD_UIDS` env secret; no real snowflakes live in the
repo (tests use the synthetic 101/102 from config/test.exs). Rows whose uid
was never backfilled are not admins until that player signs in once, which
is also how a row gets its snowflake in the first place.

## Display name self-edit

Players -- and club admins, on any profile -- can rename in place
(`PlayerLive.Show`; `can_manage?/2` gates template and events server-side).
Deliberate non-features: no name history, no uniqueness check -- the snowflake
is the identity and duplicate display names are resolved socially. The Sheets
import never updates `name` on existing rows (`find_or_create_player` only
sets it at creation), so edits survive re-imports and nothing writes back to
the sheet.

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

## Predecessor Static Site

The predecessor of this app is a Jekyll static site: live at
<https://qcriichi.com>, repo `github.com/Queen-City-Riichi/qcriichi.com`.

Last synced 2026-12-31 @ old-repo 52988f0

