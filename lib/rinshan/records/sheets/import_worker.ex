defmodule Rinshan.Records.Sheets.ImportWorker do
  @moduledoc """
  Oban worker running the full Google Sheets import (`Import.sync_all/1`).

  Scheduled as a gated `:cron` tick (`*/15 * * * *`, `args: %{"gated" =>
  true}`) rather than at a fixed hour, because the Fly deployment scales
  to zero: a wall-clock entry would only fire if some request happened to
  wake the machine within that exact minute. Instead, every tick asks
  "has the import completed within the current cycle already?" — the
  cycle rolling over at **6pm Eastern**, since records get keyed in the
  1-6pm window and evening visitors (during games) should see that
  day's entries immediately. Days with no visitors import nothing, but
  nobody sees a stale leaderboard either.

  Jobs enqueued **without** the `gated` flag (e.g. by hand) always run.
  The guard reads `oban_jobs` itself — completed rows survive 7 days under
  the pruner config, so no extra state table is needed.

  Before anything runs, jobs **cancel** (rather than complete) when any
  leaderboard references Sheets but GSS has no service-account credentials —
  a misconfigured deploy surfaces as a cancelled job pointing at
  `docs/secrets.md`, never as a clean-looking run that imported nothing.
  Cancels don't trip the cycle gate, so the next tick retries once
  credentials exist.

  `Rinshan.Records.Sheets.ImportBootTick` additionally enqueues one
  gated tick on every application boot, so waking the scale-to-zero
  server imports without waiting for a cron boundary.

  `sync_all/1` contains per-board sheet/DB failures as warnings, so this
  worker normally succeeds even when some workbooks are unreadable; only
  infrastructure errors (e.g. the repo being down) reach Oban retries.
  The `imports` queue runs at concurrency 1, so runs never overlap within
  a node.
  """

  use Oban.Worker, queue: :imports, max_attempts: 2

  import Ecto.Query

  require Logger

  alias Oban.Job
  alias Rinshan.Repo
  alias Rinshan.Records.Leaderboard
  alias Rinshan.Records.Sheets.Import

  @timezone "America/New_York"
  @worker Enum.join(Module.split(__MODULE__), ".")
  @tick_coalesce_seconds 60

  @missing_credentials """
  Google Sheets credentials are not configured: set the GOOGLE_SERVICE_ACCOUNT_JSON \
  environment variable, or (in dev) create config/google_api_keys/service_account.json \
  — see docs/secrets.md\
  """

  @doc """
  Enqueues a gated import tick (skips if the current cycle's run already
  completed). Options: `:delay` (seconds, default 0) and `:tags`.
  Identical ticks within a minute collapse to one job, covering boot
  storms and cron/manual overlap.
  """
  @spec schedule_gated_tick(Keyword.t()) :: {:ok, Oban.Job.t() | nil} | {:error, term()}
  def schedule_gated_tick(opts \\ []) do
    job_opts =
      [
        unique: [
          fields: [:args],
          period: @tick_coalesce_seconds,
          states: [:scheduled, :available]
        ]
      ]
      |> Keyword.merge(
        if(delay = opts[:delay], do: [scheduled_in: delay], else: []) ++
          if(tags = opts[:tags], do: [tags: tags], else: [])
      )

    Oban.insert(__MODULE__.new(%{"gated" => true}, job_opts))
  end

  @impl true
  def perform(%Oban.Job{args: args}) do
    cond do
      sheets_pending?() && !gss_configured?() ->
        Logger.error("[Sheets.Import] #{@missing_credentials}")
        {:cancel, @missing_credentials}

      Map.get(args, "gated") && completed_this_cycle?() ->
        {:ok, %{skipped: :already_imported_this_cycle}}

      true ->
        summary = Import.sync_all([])
        Logger.info("[Sheets.Import] run complete: #{summarize(summary)}")

        {:ok,
         %{
           players_created: summary.players.players_created,
           players_updated: summary.players.players_updated,
           games_inserted: board_sum(summary, :games_inserted),
           games_failed: board_sum(summary, :games_failed),
           rating_refreshes: summary.rating_refreshes
         }}
    end
  end

  defp sheets_pending? do
    Repo.exists?(from(l in Leaderboard, where: not is_nil(l.sheets_id)))
  end

  # Mirrors GSS's own auth resolution (:token_generator, :goth, :source, :json).
  defp gss_configured?, do: GSS.Auth.configured?()

  @doc """
  Whether a completed `ImportWorker` job finished within the current
  import cycle — i.e. since the most recent 6pm Eastern. `now` is
  injectable for deterministic tests.
  """
  @spec completed_this_cycle?(DateTime.t()) :: boolean()
  def completed_this_cycle?(now \\ DateTime.utc_now()) do
    Job
    |> where([j], j.worker == ^@worker)
    |> where([j], j.state == "completed")
    |> where([j], j.completed_at >= ^cycle_boundary(now))
    |> Repo.exists?()
  end

  defp cycle_boundary(now) do
    {:ok, et_now} = DateTime.shift_zone(now, @timezone)
    today = DateTime.new!(DateTime.to_date(et_now), cycle_clock(), @timezone)

    if DateTime.compare(et_now, today) == :lt do
      DateTime.new!(Date.add(DateTime.to_date(et_now), -1), cycle_clock(), @timezone)
    else
      today
    end
  end

  defp cycle_clock, do: ~T[18:00:00.000000]

  # Cycle rolls over at 6pm Eastern: records are keyed in the 1-6pm window,
  # so evening visitors (during games) see the fresh day without waiting
  # for tomorrow's boundary. 6am ET DST transitions keep 18:00 well-defined.

  defp summarize(summary) do
    "players created=#{summary.players.players_created} updated=#{summary.players.players_updated} | " <>
      "games inserted=#{board_sum(summary, :games_inserted)} skipped=#{board_sum(summary, :games_skipped)} " <>
      "failed=#{board_sum(summary, :games_failed)} | rating_refreshes=#{inspect(summary.rating_refreshes)}"
  end

  defp board_sum(summary, key) do
    Enum.reduce(summary.leaderboards, 0, fn {_name, counts}, acc ->
      acc + Map.fetch!(counts, key)
    end)
  end
end
