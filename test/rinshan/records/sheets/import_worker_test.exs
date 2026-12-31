defmodule Rinshan.Records.Sheets.ImportWorkerTest do
  use Rinshan.DataCase
  use Oban.Testing, repo: Rinshan.Repo

  alias Rinshan.Records
  alias Rinshan.Records.Game
  alias Rinshan.Records.Sheets.ImportWorker
  alias Rinshan.RecordsFixtures
  alias Rinshan.Repo

  test "a run with no leaderboards completes cleanly" do
    assert perform_job(ImportWorker, %{}) == :ok
  end

  test "unreachable sheets degrade to a clean run, not a retry" do
    RecordsFixtures.leaderboard_fixture(%{
      name: "Club 2026",
      year: 2026,
      sheets_id: "unreachable"
    })

    # no GSS auth exists in the test environment; failures are contained
    # per board inside sync_all, so the job must still report success
    assert perform_job(ImportWorker, %{}) == :ok

    assert Repo.aggregate(Game, :count) == 0
    assert Records.list_leaderboards() |> length() == 1
  end

  test "queue keeps runs serialized" do
    assert to_string(ImportWorker.__opts__()[:queue]) == "imports"
  end

  test "crontab entry targets this worker on a daily Eastern schedule" do
    crontab =
      :rinshan
      |> Application.fetch_env!(Oban)
      |> Keyword.fetch!(:cron)
      |> Keyword.fetch!(:crontab)

    assert [{expr, ImportWorker, opts}] = crontab
    assert expr == "0 9 * * *"
    assert Keyword.get(opts, :timezone) == "America/New_York"
  end
end
