defmodule Rinshan.Records.Sheets.ImportWorker do
  @moduledoc """
  Oban worker running the full Google Sheets import (`Import.sync_all/1`).

  Scheduled as a gated `:cron` tick (`*/15 * * * *`, `args: %{"gated" =>
  true}`) rather than at a fixed hour, because the Fly deployment scales
  to zero: a wall-clock entry would only fire if some request happened to
  wake the machine within that exact minute. Instead, every tick asks
  "has the import completed today (Eastern) already?" — the first visitor
  of the day boots the app, the next tick runs the import, and all
  following ticks are cheap no-ops. Days with no visitors import nothing,
  but nobody sees a stale leaderboard either.

  Jobs enqueued **without** the `gated` flag (e.g. by hand) always run.
  The guard reads `oban_jobs` itself — completed rows survive 7 days under
  the pruner config, so no extra state table is needed.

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
  alias Rinshan.Records.Sheets.Import

  @timezone "America/New_York"
  @worker Enum.join(Module.split(__MODULE__), ".")

  @impl true
  def perform(%Oban.Job{args: args}) do
    if Map.get(args, "gated") && completed_today?() do
      {:ok, %{skipped: :already_imported_today}}
    else
      summary = Import.sync_all([])
      Logger.info("[Sheets.Import] run complete: #{summarize(summary)}")

      {:ok,
       %{
         players_created: summary.players.players_created,
         players_updated: summary.players.players_updated,
         games_inserted: board_sum(summary, :games_inserted),
         games_failed: board_sum(summary, :games_failed),
         replays: summary.replays
       }}
    end
  end

  @doc """
  Whether a completed `ImportWorker` job finished on or after midnight
  Eastern. `now` is injectable for deterministic tests.
  """
  @spec completed_today?(DateTime.t()) :: boolean()
  def completed_today?(now \\ DateTime.utc_now()) do
    Job
    |> where([j], j.worker == ^@worker)
    |> where([j], j.state == "completed")
    |> where([j], j.completed_at >= ^et_midnight(now))
    |> Repo.exists?()
  end

  defp et_midnight(now) do
    {:ok, et_now} = DateTime.shift_zone(now, @timezone)
    DateTime.new!(DateTime.to_date(et_now), ~T[00:00:00.000000], @timezone)
  end

  defp summarize(summary) do
    "players created=#{summary.players.players_created} updated=#{summary.players.players_updated} | " <>
      "games inserted=#{board_sum(summary, :games_inserted)} skipped=#{board_sum(summary, :games_skipped)} " <>
      "failed=#{board_sum(summary, :games_failed)} | replay divisions=#{inspect(summary.replays)}"
  end

  defp board_sum(summary, key) do
    Enum.reduce(summary.leaderboards, 0, fn {_name, counts}, acc ->
      acc + Map.fetch!(counts, key)
    end)
  end
end
