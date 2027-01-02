# Dev Notes

## Terminology: hands, rounds, hanchan

A **hand** (一局) is one deal. A **round** in `games.rounds` (1 or 2) is a set
of dealer rotations: `rounds: 1` is a **tonpuu** (東風; "East-only" in the UI's
game-card labels is the direct translation and a fine synonym), `rounds: 2` is
a **hanchan** (半荘, East-South). Unless ended early by a player losing all
their points ("busting"), a tonpuu is usually 4 hands and a hanchan is 8, but
both can gain additional hands due to dealer repeats. The 半荘/Hanchan column
counts hanchan, so a tonpuu records as 0.5 and "Avg" (Total ÷ hanchan) doubles
East-only games. Don't gloss hanchan as a "full hand" -- hands are the smaller
unit.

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

- **Ties are head-bump broken for rating purposes** (`finish_order/1`), even
  in split-uma games, because the Elixir `openskill` port (1.0.1) has no tie
  support: `PlackettLuce.rate/2` ignores its options and ranks purely by
  list position. If tie-correct math is ever wanted, it must be ported (the
  Python/JS references support explicit `ranks` with duplicates).
- `openskill` 1.0.1 is a port of an older JS release - do **not** cross-check
  numbers against current openskill.me calculators; internal consistency is
  all that is promised.
- The rating fast path (inline stamp in `record_game`) races on simultaneous
  same-player_count inserts by design; the cascade refresh job is the convergence
  mechanism (idempotent, writes only changed rows).
- Backfill/re-pair after manual DB edits with `mix rinshan.refresh_ratings`.
  The boundary-seeded refresh assumes older rows are rated and unchanged; the
  unrated-history precheck falls back to full refresh when that is violated.
- The leaderboard table's Rating column is **board-frozen** (`current_ratings/3`
  with `leaderboard_id:`): each player's value as of their last game on that
  leaderboard, not their global latest - season pages stay stable as the
  overall ratings move on. Game-card deltas always reflect the rating
  history at that point in time.
- Ratings display has **no provisional/uncertainty marker** (the old `?` suffix
  for sigma > 7.5 was removed 2027-01). In a small pool sigma only tightens
  against already-settled opponents: one-game debuts stamp ~8.2 and even a
  176-game regular measured 8.26, so any threshold flags most of a board or
  nobody. The rating concept lives **only** in the leaderboard Rating-header
  tooltip (`#rating-help-{pc}`) -- deliberately not on /ruleset, which is for
  normative play rules; the rating is informational, nobody needs it to play.

## Agent & shell workflow gotchas

- **Non-interactive shells have no mise env.** `runtime.exs` features keyed on
  env vars (`DISCORD_CLIENT_*`, `CLUB_ADMIN_DISCORD_UIDS`,
  `GOOGLE_SERVICE_ACCOUNT_JSON`) silently read empty from agent shells,
  `sh -c`, or terminals opened before `.zshrc` activation ran -- tool shims
  resolve Elixir fine but export nothing. Verify config with
  `mise exec -- mix run -e ...`; devs seeing a hidden sign-in link should
  check `mise env | grep DISCORD` and re-`cd` after editing `mise.local.toml`.
- **Query data through Ecto, not `psql`.** Direct `psql` with `config/dev.exs`
  credentials can fail auth even while the app connects fine; `mix run -e` /
  `iex -S mix` always hit the right Repo with the right settings.
- **Fly GitHub auto-deploy is disabled on purpose** (`flyctl deployments
  source update -a rinshan --auto-deploy=false`): the webhook release builds a
  clean clone without the gitignored service-account file and crashes at
  `generate_build_requirements`. `.github/workflows/ci.yml` is the only deploy
  path.
  **Revisit if** the build stops needing repo-local secrets -- until then
  don't re-enable it in the Fly dashboard.
- **`erl -eval` writes `erl_crash.dump` into the working directory** when the
  expression raises (8 MB of noise, gitignored but confusing). Prefer
  `mix run -e` / a scratch `.exs` under `/tmp`.

## Stale language-server state

Both lint/analyze servers here cache state, so they will happily report against
code that no longer exists. Check this before believing a fix failed:

- **ElixirLS** republishes Dialyzer warnings only after it recompiles. Compare
  mtimes: `.elixir_ls/build/test/lib/rinshan/ebin/Elixir.<Module>.beam` and
  `.elixir_ls/iplt-*` against the source. The tell-tale is a message describing
  the previous revision while the anchor line (a comment, `@doc false`) exists
  only in the new one -- the offset came from the old beam. Save the file or
  restart the language server; wipe the `iplt-*` file if it sticks.
- **markdownlint-lsp** resolves settings and config at startup and ignores later
  edits to `.zed/settings.json` or config files. Restart it.
- Same failure mode, same tell: the reported lines no longer match the buffer.

## Static analysis coverage (Elixir 1.20 vs Dialyzer)

Measured on Elixir 1.20.5 with a scratch project, since it decides what to fix
where:

- Elixir's own type system runs during `mix compile`, so `mix precommit` already
  gates it. It catches incompatible arguments to spec'd/inferred functions,
  clauses that can never match, and unused private clauses.
- It reports **nothing** for a `@spec` naming a type another module never
  defines: `Other.Missing.t()` and a struct without `@type t` both compile clean
  (only unknown *local* types are a hard error). That single class was 18 of the
  20 Dialyzer warnings in this repo.
- Which is what `:dialyxir` is for: `mix dialyzer` defaults to the `:unknown`
  warning flag, so it covers remote types, unknown functions, and cross-module
  success typings. It is not redundant with `mix compile`.
- Cost model, measured on this repo: first-ever run (no PLTs anywhere) is about
  2 minutes; every later run is **7-9 seconds**, because the core Erlang/Elixir
  PLTs live under `$MIX_HOME` and the project PLT in `_build/<env>/` only needs
  the changed modules re-analyzed. Deleting a single `@type t` from
  `Leaderboard` surfaces 8 `unknown_type` warnings in 7s. `--quiet-with-result`
  keeps the output to one line.
- `plt_add_apps: [:mix, :ex_unit]` in `mix.exs` is **required**, not cosmetic:
  without it Dialyzer never sees those applications and reports ~a dozen bogus
  `unknown_function` warnings for `Mix.Task.run/1`, `Mix.shell/0`,
  `ExUnit.Callbacks.on_exit/1` and friends.
- Because the first run is slow on a fresh clone (~2 minutes of PLT building), it
  is reachable through `mix lint` (alias of `precommit` + `dialyzer`) rather than
  being part of `mix precommit` itself. `mix lint` must be listed in
  `preferred_envs`, since Mix resolves the environment from the top-level task
  name only and nested alias tasks are not re-resolved. CI runs the same steps,
  so `mix dialyzer --format github` is available when warnings need to show up
  inline on the run.
- **Revisit if** Elixir starts validating remote types: Dialyzer's remaining
  value is then the cross-module callgraph (the `spreadsheet_data` case under
  "GSS's loose row type"), not the `unknown_type` class.

## Markdown lint

Policy lives in `.markdownlint.jsonc` at the repo root (plus
`priv/static_pages/.markdownlint.jsonc`), not in editor config: the markdownlint
language servers, `markdownlint-cli2`, and CI all read those files, whereas
Zed/VS Code settings *override* them.

- Directory nesting gives **replacement, not inheritance**: markdownlint applies
  only the closest config file. Inheritance is explicit via `extends`, which
  markdownlint resolves when it reads a config file (`readConfig`), so it works
  in Zed's language server and markdownlint-cli2 alike. The child's own keys win
  over the inherited ones, paths are relative to the child file, and installed
  presets can be named (e.g. `markdownlint/style/prettier`). Our
  `priv/static_pages/.markdownlint.jsonc` extends the root file, so adding a
  repo-wide opt-out there automatically covers site content too. **Revisit if** a
  root rule seems ignored under `priv/static_pages/` -- the `extends` line was
  probably dropped.
- Style rules (`MD004` list markers, `MD049`/`MD050` emphasis, `MD005`/`MD007`
  list indentation) are left on their default `consistent` behaviour, so a file
  mixing `-`/`*` bullets or `*em*`/`_em_` warns. Fix the file instead of pinning
  a style repo-wide.
- `MD059` (descriptive link text) is off: published pages link with
  "see [here]" and that copy is deliberate. **Revisit if** the site gets an
  accessibility pass -- then re-enable it and rewrite the links instead.
- There is no Node toolchain in this repo (no `package.json`, no `node` in
  `mise.toml`/`.tool-versions`), by design: Tailwind, daisyUI and Heroicons all
  arrive as Hex packages. So markdownlint is enforced through the editor's
  language server, or in CI via `DavidAnson/markdownlint-cli2-action`, which
  pins the markdownlint version. `npx -y markdownlint-cli2` works for a one-off
  local check but needs a global Node, network access, and an unpinned version.
  Build-directory `.md` copies must be excluded, e.g.
  `npx markdownlint-cli2 "**/*.md" "#deps/**" "#_build/**" "#.elixir_ls/**" "#priv/static/**"`.
  The `#.elixir_ls/**` ignore matters because that build directory holds copies
  of the static pages whose `extends` target no longer resolves there, which
  makes the CLI error out instead of linting.

## LiveViewTest / LazyHTML quirks

Hit while writing this suite; revisit/cull if it stops matching how the tests
are actually written (older tests mostly avoided `LazyHTML` directly).

- `assert_redirect` comes from `Phoenix.LiveViewTest` and expects a *view*;
  for controller `conn` redirects assert `conn.status == 302` plus the
  `location` header instead.
- `LazyHTML.filter/2` matches only root-level nodes -- deep id lookups need
  `LazyHTML.query_by_id` (what `has_element?` uses internally); `#id` filters
  silently return nothing.
- No `:nth-child` support; `has_element?` with a text argument is unreliable
  on multi-match selectors -- scope the selector to a single element first.
- Assertions run against rendered HTML, so apostrophes are escaped: match
  `can&#39;t be blank`, not `can't be blank`.

## Oban

Added 2026-12-31 for rating cascade jobs (`RefreshWorker`, queue
`:ratings`). The 2027-01 refresh design is a **durable timer chain with an
external floor**, three pieces, none substitutable for another:

- **Chain (the ticker)**: every gated `ImportWorker` run (`args:
  %{"gated" => true}`) re-enqueues the next gated tick — ~30 minutes out
  (`refresh_window_seconds/0`), 5 minutes after a credentials cancel. A
  gated tick syncs only when the last *real* completion is inside the
  window; skip-completions self-mark `meta.skipped` and are excluded from
  that check, or the chain's no-op ticks would keep the gate shut forever.
  The scheduled row is just an `oban_jobs` record, so the chain ticks
  while the machine is awake and a row gone due during downtime executes
  seconds after the next boot *or resume* — wake-time freshness needs no
  request-path probing, and `scheduled` rows are never pruned. Extra
  ticks from boots, the floor call, or manual runs coalesce into the
  pending row (unique on args, 60s window); duplicate chains that slip
  through re-merge on the next insert.
- **Floor (the wall clock)**: `.github/workflows/nightly-import.yml` POSTs
  `/api/imports` (bearer `RINSHAN_API_TOKEN`) at 6:07pm ET (both DST
  variants). A down machine cannot execute a due row, so on zero-visitor
  days this alone guarantees the 1-6pm keying window lands before evening
  players look. A red run plus no completed import by the next evening is
  the alarm for a broken token or deploy.
- **Boot tick (the seed)**: `ImportBootTick` (~15s after cold boot)
  covers chains lost before the design settled — first deploy, exhausted
  retries then pruned rows. Its tick joins the pending chain when one
  exists.

Why no `:cron` crontab (removed from `config.exs`): OSS `Oban.Cron` has
**no catch-up at all** — no persisted slot state, ticks missed during
downtime are simply gone (verified in deps at 2.24.3; "guaranteed"
rescheduling is Oban Pro only) — and under `auto_stop_machines =
'suspend'` proxy resumes are *not* boots, so boot ticks don't fire for
them either while the cron timer evaluates against a guest clock that
lags until NTP re-syncs. A due job row is the correct primitive: durable,
evaluated whenever the VM next runs. **Revisit if** tempted to "fix"
missed in-app ticks by assuming they recover — they don't.

Consequences, accepted: while visitors keep the machine up, boards trail
the sheet by ≤ the chain window; on days nobody visits, by until the
6:07pm floor. Oban retries are themselves durable scheduled rows, so a
crashed perform keeps the chain alive without special handling. The
`imports` queue is concurrency 1, so runs never overlap on a node.
Completed runs broadcast `ImportWorker` on PubSub topic
`"sheets:imported"`; `LeaderboardLive.Index` subscribes on connect and
re-queries open boards (preserving expand/table state) — the only
subscriber; **Revisit if** adding PubSub consumers.

- **Revisit if** an always-on machine ever makes idle polling expensive:
  `perform/1` already sees the sync summary, so stretching the next delay
  after consecutive zero-change ticks (30m → 2h cap, reset on change)
  fits in one function. Likely not worth it — the machine is only awake
  because traffic arrived recently, so uptime already tracks demand.
- **Revisit if** the window should shrink or boards should sync
  individually: a Drive `files.get?fields=modifiedTime` probe (Req +
  GSS's existing token path) is one cheap call per spreadsheet; storing
  a per-board last-seen value lets `sync_all` skip unchanged boards.
  Caveats: file-level granularity (boards sharing one workbook refresh as
  a unit) and the probe must fail open — metadata errors mean sync
  anyway, never skip.

## CI and deploy gating

`.github/workflows/ci.yml` runs the markdown and Elixir checks, then deploys.

- The deploy job lives in the **same workflow file** as the checks: `needs:`
  cannot reference another workflow's job. **Revisit if** CI is ever split into
  separate `ci.yml` / `deploy.yml` files -- a failing check would then no longer
  block a deploy, and the gate has to move to branch protection instead.
- The cache covers `deps`, `_build`, and `~/.mix`. `_build` holds the project
  Dialyzer PLT and `~/.mix` the shared core Erlang/Elixir PLTs; drop either and
  every run pays the ~2 minute PLT build again.
- The Postgres service's `POSTGRES_PASSWORD: example` is not arbitrary: it matches
  the credentials hardcoded in `config/test.exs`, which is what the tests actually
  connect with.

## Migrations & Fly deployment

`InitSchema` (which includes Oban via `Oban.Migration.up()`, v14) is the baseline
migration; later schema changes normally use incremental migrations, which run
automatically on deploy via `release_command` (`/app/bin/migrate`).

The Fly deployment (`rinshan.fly.dev`) is the **release candidate for the new
production site**. Prefer incremental migrations over destructive DB resets,
though pre-cutover a clean reset is easy to recreate from Sheets/seeds and isn't
a big headache. **Revisit if** after go-live: once `qcriichi.com` is live, a DB
reset stops being a cheap option.

### Cold starts (Fly autostop)

Measured 2027-01-01 (shared-cpu 1x / 512mb, `iad`, from a residential
upstream; treat absolute values as ballpark):

| state | `/` | `/leaderboards` (follows redirect) |
| --- | --- | --- |
| cold boot (~6 min idle) | **4.7–5.3s** | cold-boot path ~2.1s once the machine is up |
| warm | 0.16s | 0.69–0.91s |

- Boot, not the database, is the dominant cold cost: the first DB query
  after a **Neon** sleep (it scales to zero too, ~5 min idle) adds ~1.4s
  on top of a booted machine; a cold visitor hitting a page that queries
  pays boot + wake before any HTML.
- `fly.toml` uses `auto_stop_machines = 'suspend'`: resumed in a few
  hundred ms instead of re-booting, and suspended machines bill as
  stopped ones (storage only). This machine (512mb, no swap/schedule)
  meets the current suspend requirements. Resume is still *best-effort* —
  after deploys, host migrations, or if Fly can't snapshot, it degrades to
  a plain boot — so don't remove code paths that assume a cold start.
  **Revisit if** resume misbehaves (check `fly machine status` for
  `suspended` between visits); worst case it's a config revert to `'stop'`
  with no other change needed.
- **Revisit if** cold starts still dominate the first impression: the
  reserved next step is Cloudflare in front of `qcriichi.com` at cutover
  (Cache Rules on the static `PageController` routes + `cache-control:
  public, s-maxage` there, after auditing those responses never write a
  session cookie). A pre-rendered static shell (Pages/Workers, Phoenix on
  a subdomain) is the bigger, higher-drift-risk variant — hold both; the
  nightly-import cron's POST to `/api/imports` already warms boot + pool +
  Neon at 6:07pm ET, which is when the club's Discord-shaped traffic
  spikes.

## Go-live (`qcriichi.com` cutover)

Plan: point `qcriichi.com` at the existing Fly app (`rinshan.fly.dev`) and keep
its database. Beyond pointing the domain at Fly and adding the custom
domain/cert on Fly:

- Update `PHX_HOST` (currently `rinshan.fly.dev` in `fly.toml` `[env]`, read by
  `runtime.exs` for `url: [host: ...]` / OG URLs), else links and OG tags still
  target `rinshan.fly.dev`.
- Register `https://qcriichi.com/auth/discord/callback` as a redirect URI in the
  Discord OAuth app (alongside the `rinshan.fly.dev` one), else Discord sign-in
  on `qcriichi.com` won't complete.

## Leaderboard end dates

- `leaderboards.end_date` is stored and DB-owned, **not** computed from
  `max(games.played_at)`: last-game date was a one-time backfill heuristic for
  already-closed seasons, while active seasons have a published end date that
  later game imports must not shift. The Sheets importer never updates
  `leaderboards` rows, so imports cannot clobber `end_date`.
  `Leaderboard.effective_end_date/1` falls back to December 31 of `year` when
  `end_date` is `nil` (friendly boards keep `nil`). `Club 2027` is seeded to
  `2027-12-19` (the published club season end from the old `/leaderboard/`
  page); historical club boards were backfilled in `AddEndDateToLeaderboards`
  with their last `played_at` converted to `America/New_York` (not UTC --
  several late-evening games land after midnight UTC and belong to the prior
  local day).
- **Revisit if** club seasons settle on a fixed calendar end rule, friendly
  seasons also get explicit end dates, or an admin leaderboard edit UI is
  added (until then, future club seasons need `end_date` set via seed or manual
  DB update): the Dec 31 fallback and per-season seed values are placeholders
  for that rule.

## GSS's loose row type

`elixir_google_spreadsheets` declares `@type spreadsheet_data :: [String.t()]`,
although the Sheets API answers with one list *per row*. `Sheets.fetch_sheet/2`
therefore passes the response through `Sheets.table_rows/1`, which re-narrows the
shape and yields `{:error, {:unexpected_shape, term()}}` for anything else.
Without that hop Dialyzer reports `column_keys/1` as breaking its contract and
the old `with/else` catch-all as unreachable. `table_rows/1` is deliberately
public with `@doc false`: as a `defp` Dialyzer checks its clauses against the
type coming from its callers (so the `is_list/1` guard looks impossible and the
`{:ok, _, _}` arm unreachable) and never consults its `@spec`. **Revisit if** the
dependency ships a correct spec -- then `table_rows/1` can collapse back into a
plain `{:ok, [headers | rows]}` pattern.

## Identity & permissions

- Handle-based matching (Sheets import, submission API, Discord login) always
  prefers `discord_uid`; a handle hit may only claim rows with
  `discord_uid IS NULL` and backfills the snowflake. Consequence: a player's
  first sign-in permanently pins their identity -- and club-admin rights hang
  off that too, so a snowflake-listed admin whose row predates backfill only
  gains powers after one login.
- Club admins = a snowflake allowlist (`CLUB_ADMIN_DISCORD_UIDS` secret;
  empty grants nobody, real values never live in the repo, tests use
  synthetic 101/102). `Rinshan.Records.admin?/1` is the single choke point
  every management gate calls, so swapping the source (e.g. to a column)
  later is a one-function diff.
- The Sheets import never writes `name` to existing rows -- it is set at
  creation, then belongs to the player (self-service rename; no history, no
  uniqueness checks: the snowflake is the identity, duplicate names are
  resolved socially).
- Login persists only the player id in the session cookie; no Discord access
  or refresh token is ever stored, and failed identity matches never create
  players.
- Deferred: an `officer` role gating a web game-entry form.

## TODO: Compute/validate score totals when recording a game

`Records.record_game` currently trusts caller-supplied `points`, `uma`, and
`plus_minus_tenths`. Compute final score in-app from the leaderboard ruleset and
at minimum validate consistency (e.g. sum of final scores / leftover points).
`Rinshan.Records.Scoring` (`review/4`, `uma_at/4`, `final_tenths/5`) is the
source of those expectations.

**Revisit if:** any second game-entry client appears (the deferred officer
web form is the known candidate) -- trusting caller math is only safe while
every submitter is one bot we control, so this should land *before* that form
ships.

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

**Revisit if:** a sheet actually pools fractionally, or the floating-uma
tournament rule ships -- then decide the convention (decimal column?
uma-in-tenths? largest-remainder allocation?) before importing any such data.

## TODO: Re-audit the `Rinshan.Records.Scoring` public contract

Manual pass over `scoring.ex` before it becomes the validation core for
`record_game`/the API:

- `uma_at/4` placement nullability was inherited from the old private
  `expected_uma` helper, not designed: the catch-all clause returns `nil`
  for genuine unknowns *and* silently swallows junk (`"2"` → `nil`, no
  error). Decide: (a) document nil-tolerant data-adapter semantics and add
  an explicit `nil` clause while raising on non-integer junk, or (b)
  require positive integers and make callers handle their own nils.
  Note the asymmetry vs the `player_count` guards, which raise.
- Re-check that `review/4` result contracts (`nil` expectation => check
  stands down) are what the strict API-validation pass will want; the
  importer deliberately never fails on discrepancies, the API should.
- `order_results` collapses duplicate `player_key`s silently (last wins);
  fine for sheets (dups are rejected downstream by `record_game`) but
  worth a decision once `PerGame` lands.

**Revisit if:** the strict `record_game`/API validation pass starts -- the
`uma_at/4` semantics decision gates it, and the audit must happen before
`Scoring` becomes the enforcement point rather than the advisory one.

## Predecessor Static Site

The predecessor of this app is a Jekyll static site: live at
<https://qcriichi.com>, repo `github.com/Queen-City-Riichi/qcriichi.com`.

Last synced 2026-12-31 @ old-repo 52988f0

Leaderboards are an intentional divergence: the old site shows yonma and sanma
side by side only because it embeds the Sheets, whereas this app uses a
page-level size toggle plus a show-all control. Don't "restore parity" by
reintroducing the paired layout or a provisional-rating marker.
