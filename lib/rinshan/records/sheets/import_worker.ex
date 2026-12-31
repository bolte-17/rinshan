defmodule Rinshan.Records.Sheets.ImportWorker do
  @moduledoc """
  Oban worker running the full Google Sheets import (`Import.sync_all/1`).

  Wired as the daily `:cron` entry in `config/config.exs`; the `imports`
  queue has concurrency 1 so scheduled and ad-hoc runs never overlap
  within this node. `sync_all/1` already contains per-board sheet/DB
  failures as warnings, so this job normally succeeds even when some
  workbooks are unreadable; only infrastructure errors (e.g. the repo
  being down) reach Oban for a retry.
  """

  use Oban.Worker, queue: :imports, max_attempts: 2

  require Logger

  alias Rinshan.Records.Sheets.Import

  @impl true
  def perform(%Oban.Job{}) do
    summary = Import.sync_all([])
    Logger.info("[Sheets.Import] run complete: #{summarize(summary)}")
    :ok
  end

  defp summarize(%{players: players, leaderboards: boards, replays: replays}) do
    games = sum(boards, & &1.games_inserted)
    skipped = sum(boards, & &1.games_skipped)
    failed = sum(boards, & &1.games_failed)

    "players created=#{players.players_created} updated=#{players.players_updated} | " <>
      "games inserted=#{games} skipped=#{skipped} failed=#{failed} | " <>
      "replay divisions=#{inspect(replays)}"
  end

  defp sum(boards, field),
    do: boards |> Enum.map(fn {_name, counts} -> field.(counts) end) |> Enum.sum()
end
