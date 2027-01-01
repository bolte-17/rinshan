defmodule Rinshan.Records.Sheets.ImportWorkerTest do
  use Rinshan.DataCase
  use Oban.Testing, repo: Rinshan.Repo

  alias Oban.Job
  alias Rinshan.Records
  alias Rinshan.Records.Game
  alias Rinshan.Records.Sheets.ImportWorker
  alias Rinshan.RecordsFixtures
  alias Rinshan.Repo

  @worker_name "Rinshan.Records.Sheets.ImportWorker"

  defp completed_job(%DateTime{} = completed_at) do
    %Job{
      worker: @worker_name,
      queue: "imports",
      state: "completed",
      args: %{"gated" => true},
      completed_at: DateTime.truncate(completed_at, :microsecond)
    }
    |> Repo.insert!()
  end

  @doc "Stand-in auth MFA: token fetch fails fast, exercising per-board containment."
  def bogus_token, do: {:error, :no_credentials_in_test}

  defp restore_token_generator(:unset) do
    Application.delete_env(:elixir_google_spreadsheets, :token_generator)
  end

  defp restore_token_generator(value) do
    Application.put_env(:elixir_google_spreadsheets, :token_generator, value)
  end

  describe "completed_this_cycle?/1" do
    test "marks runs since the last 6pm Eastern as done" do
      # now = Jul 4 02:00Z = Jul 3 22:00 EDT -> boundary Jul 3 18:00 EDT (22:00Z)
      now = ~U[2026-07-04 02:00:00.000000Z]

      refute ImportWorker.completed_this_cycle?(now)

      completed_job(~U[2026-07-04 01:00:00.000000Z])
      assert ImportWorker.completed_this_cycle?(now)
    end

    test "an afternoon run holds the gate closed until the 6pm rollover" do
      # now = Jul 4 16:00Z = Jul 4 12:00 EDT -> still the Jul 3 18:00 cycle
      now = ~U[2026-07-04 16:00:00.000000Z]

      # an 11am EDT import counts against the current cycle...
      completed_job(~U[2026-07-04 15:00:00.000000Z])
      assert ImportWorker.completed_this_cycle?(now)

      # ...but a run from yesterday afternoon (pre-rollover) does not
      Repo.delete_all(Job)
      completed_job(~U[2026-07-03 21:00:00.000000Z])
      refute ImportWorker.completed_this_cycle?(now)
    end

    test "runs before the current 6pm Eastern boundary do not count" do
      now = ~U[2026-07-04 02:00:00.000000Z]

      # Jul 3 03:00Z = Jul 2 23:00 EDT: previous cycle
      completed_job(~U[2026-07-03 03:00:00.000000Z])
      refute ImportWorker.completed_this_cycle?(now)
    end

    test "only completed jobs count" do
      now = DateTime.utc_now()
      completed = completed_job(now)

      completed
      |> Ecto.Changeset.change(state: "available", completed_at: nil)
      |> Repo.update!()

      refute ImportWorker.completed_this_cycle?(now)
    end

    test "other workers' completions are ignored" do
      %Job{worker: "SomeOtherWorker", state: "completed", completed_at: DateTime.utc_now()}
      |> Repo.insert!()

      refute ImportWorker.completed_this_cycle?()
    end
  end

  describe "perform" do
    test "ungated jobs always run and report the summary" do
      assert {:ok, result} = perform_job(ImportWorker, %{})

      assert result == %{
               players_created: 0,
               players_updated: 0,
               games_inserted: 0,
               games_failed: 0,
               rating_refreshes: []
             }
    end

    test "gated jobs skip once the current cycle (since 6pm ET) ran" do
      completed_job(DateTime.utc_now())

      assert {:ok, %{skipped: :already_imported_this_cycle}} =
               perform_job(ImportWorker, %{"gated" => true})
    end

    test "gated jobs run when the last completion predates the cycle" do
      completed_job(~U[2026-07-01 02:00:00.000000Z])

      assert {:ok, result} = perform_job(ImportWorker, %{"gated" => true})
      refute Map.has_key?(result, :skipped)
    end

    test "missing service-account credentials cancel the job with a pointer" do
      RecordsFixtures.leaderboard_fixture(%{
        name: "Club 2026",
        year: 2026,
        sheets_id: "unreachable"
      })

      # the test env configures no GSS auth: a board waiting on Sheets must
      # surface as a cancelled job pointing at the secret, not an empty success
      assert {:cancel, reason} = perform_job(ImportWorker, %{})
      assert reason =~ "GOOGLE_SERVICE_ACCOUNT_JSON"
      assert reason =~ "docs/secrets.md"

      assert Repo.aggregate(Game, :count) == 0
      assert Records.list_leaderboards() |> length() == 1
    end

    test "configured GSS degrades per-board read failures to a clean run" do
      RecordsFixtures.leaderboard_fixture(%{
        name: "Club 2026",
        year: 2026,
        sheets_id: "unreachable"
      })

      previous = Application.get_env(:elixir_google_spreadsheets, :token_generator, :unset)
      on_exit(fn -> restore_token_generator(previous) end)

      Application.put_env(
        :elixir_google_spreadsheets,
        :token_generator,
        {__MODULE__, :bogus_token, []}
      )

      assert {:ok, result} = perform_job(ImportWorker, %{})
      assert result.players_created == 0
      assert Repo.aggregate(Game, :count) == 0
    end
  end

  describe "configuration" do
    test "queue keeps runs serialized" do
      assert to_string(ImportWorker.__opts__()[:queue]) == "imports"
    end

    test "crontab schedules a gated tick, not a wall-clock run" do
      crontab =
        :rinshan
        |> Application.fetch_env!(Oban)
        |> Keyword.fetch!(:cron)
        |> Keyword.fetch!(:crontab)

      assert [{expr, ImportWorker, opts}] = crontab
      assert expr == "*/15 * * * *"
      assert Keyword.get(opts, :args) == %{"gated" => true}
    end
  end

  describe "schedule_gated_tick/1" do
    test "enqueues a delayed gated job" do
      assert {:ok, job} = ImportWorker.schedule_gated_tick(delay: 15, tags: ["boot"])
      assert job.args == %{"gated" => true}
      assert job.queue == "imports"

      assert [enqueued] = all_enqueued(worker: ImportWorker)
      assert enqueued.args == %{"gated" => true}
      assert DateTime.compare(enqueued.scheduled_at, DateTime.utc_now()) == :gt
    end

    test "identical ticks within the coalescing window collapse to one job" do
      assert {:ok, first} = ImportWorker.schedule_gated_tick(delay: 15)

      # conflicts return the pending job rather than inserting a row
      assert {:ok, %Oban.Job{}} = ImportWorker.schedule_gated_tick(delay: 15)

      assert [enqueued] = all_enqueued(worker: ImportWorker)
      assert enqueued.id == first.id
    end

    test "boot ticks are skipped in the test environment by design" do
      # Oban testing mode is the guard; run/0 must not insert anything
      assert Rinshan.Records.Sheets.ImportBootTick.run() == :ok
      assert all_enqueued(worker: ImportWorker) == []
    end
  end
end
