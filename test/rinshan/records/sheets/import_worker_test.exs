defmodule Rinshan.Records.Sheets.ImportWorkerTest do
  use Rinshan.DataCase
  use Oban.Testing, repo: Rinshan.Repo

  import Ecto.Query

  alias Oban.Job
  alias Rinshan.Records
  alias Rinshan.Records.Game
  alias Rinshan.Records.Sheets.ImportWorker
  alias Rinshan.RecordsFixtures
  alias Rinshan.Repo

  @worker_name "Rinshan.Records.Sheets.ImportWorker"

  defp completed_job(%DateTime{} = completed_at, meta \\ %{}) do
    %Job{
      worker: @worker_name,
      queue: "imports",
      state: "completed",
      args: %{"gated" => true},
      meta: meta,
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

  describe "fresh?/1" do
    test "a completed run inside the window counts as fresh" do
      now = ~U[2026-07-04 02:00:00.000000Z]

      refute ImportWorker.fresh?(now)

      completed_job(DateTime.add(now, -600, :second))
      assert ImportWorker.fresh?(now)
    end

    test "runs outside the window do not count" do
      now = ~U[2026-07-04 02:00:00.000000Z]
      w = ImportWorker.refresh_window_seconds()

      completed_job(DateTime.add(now, -4 * w, :second))
      refute ImportWorker.fresh?(now)

      completed_job(DateTime.add(now, -(w + 1), :second))
      refute ImportWorker.fresh?(now)

      completed_job(DateTime.add(now, -(w - 1), :second))
      assert ImportWorker.fresh?(now)
    end

    test "skip-completions do not count, so the chain never self-freezes" do
      now = ~U[2026-07-04 02:00:00.000000Z]

      completed_job(DateTime.add(now, -600, :second), %{"skipped" => "fresh"})
      refute ImportWorker.fresh?(now)

      completed_job(DateTime.add(now, -300, :second))
      assert ImportWorker.fresh?(now)
    end

    test "only completed jobs count" do
      now = DateTime.utc_now()
      completed = completed_job(now)

      completed
      |> Ecto.Changeset.change(state: "available", completed_at: nil)
      |> Repo.update!()

      refute ImportWorker.fresh?(now)
    end

    test "other workers' completions are ignored" do
      %Job{worker: "SomeOtherWorker", state: "completed", completed_at: DateTime.utc_now()}
      |> Repo.insert!()

      refute ImportWorker.fresh?()
    end
  end

  describe "perform" do
    test "ungated jobs always run, report the summary, and extend the chain" do
      assert {:ok, result} = perform_job(ImportWorker, %{})

      assert result == %{
               players_created: 0,
               players_updated: 0,
               games_inserted: 0,
               games_failed: 0,
               rating_refreshes: []
             }

      assert [next] = all_enqueued(worker: ImportWorker)
      assert next.args == %{"gated" => true}
      assert "chain" in next.tags
      assert DateTime.compare(next.scheduled_at, DateTime.utc_now()) == :gt
    end

    test "gated jobs skip while the data is fresh" do
      completed_job(DateTime.utc_now())

      assert {:ok, %{skipped: :fresh}} = perform_job(ImportWorker, %{"gated" => true})

      # skipping still keeps the timer chain alive
      assert [next] = all_enqueued(worker: ImportWorker)
      assert "chain" in next.tags
    end

    test "gated jobs run when the last completion is outside the window" do
      completed_job(DateTime.add(DateTime.utc_now(), -2 * 3600, :second))

      assert {:ok, result} = perform_job(ImportWorker, %{"gated" => true})
      refute Map.has_key?(result, :skipped)
    end

    test "a completed run broadcasts so open LiveViews re-render" do
      Phoenix.PubSub.subscribe(Rinshan.PubSub, "sheets:imported")

      assert {:ok, _} = perform_job(ImportWorker, %{})
      assert_receive ImportWorker
    end

    test "skipped runs broadcast nothing" do
      Phoenix.PubSub.subscribe(Rinshan.PubSub, "sheets:imported")
      completed_job(DateTime.utc_now())

      assert {:ok, %{skipped: :fresh}} = perform_job(ImportWorker, %{"gated" => true})
      refute_receive ImportWorker, 250
    end

    test "skipped ticks stamp their row so the chain can still import later" do
      # a real sync just completed, so the next gated tick will skip...
      completed_job(DateTime.utc_now())

      {:ok, tick} = Oban.insert(ImportWorker.new(%{"gated" => true}))
      assert {:ok, %{skipped: :fresh}} = ImportWorker.perform(tick)
      assert Repo.reload(tick).meta["skipped"] == "fresh"

      # ...and once that sync ages out of the window, fresh? sees the marked
      # skip as no sync at all, so the following tick imports for real
      w = ImportWorker.refresh_window_seconds()
      aged = DateTime.add(DateTime.utc_now(), -(w + 60), :second)
      Repo.update_all(from(j in Job, where: true), set: [completed_at: aged])

      refute ImportWorker.fresh?()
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

      # cancels keep the chain alive, on a retry window shorter than the
      # refresh window so a credential fix recovers while the machine lives
      assert [next] = all_enqueued(worker: ImportWorker)
      due = DateTime.diff(next.scheduled_at, DateTime.utc_now(), :second)
      assert due > 0 and due < ImportWorker.refresh_window_seconds()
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

    test "no in-app cron: the chain and the nightly floor are the schedulers" do
      refute Keyword.has_key?(Application.fetch_env!(:rinshan, Oban), :cron)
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
