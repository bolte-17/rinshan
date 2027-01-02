defmodule Rinshan.Records.Sheets.ImportWorker do
  @moduledoc """
  Oban worker running the full Google Sheets import (`Import.sync_all/1`).

  Refresh is a **durable timer chain, with a scheduled floor** — never a
  wall-clock cron: the Fly deployment scales to zero, and OSS `Oban.Cron`
  silently drops ticks missed while the machine is down. Instead, every
  `perform/1` — run, skip, or cancel — re-enqueues the next gated tick
  (`args: %{"gated" => true}`) `refresh_window_seconds/0` out (5 minutes
  after a credentials cancel). The scheduled row is just a `oban_jobs`
  record, so the chain behaves exactly right across lifecycle events:
  it ticks while the machine is awake; a row gone due during downtime
  executes on the next boot *or resume*, giving wake-time freshness
  without any mount-time probing; and extra ticks from boots, the
  nightly floor call, or manual runs coalesce into the pending row.
  Completed runs broadcast `__MODULE__` on the `"sheets:imported"` PubSub
  topic so open LiveViews re-render without a reload.

  The chain cannot fire on a down machine, so zero-visitor days would
  otherwise import nothing: `.github/workflows/nightly-import.yml` POSTs
  `/api/imports` just after 6pm Eastern, since records get keyed in the
  1-6pm window and evening players should see them during games.

  Jobs enqueued **without** the `gated` flag (e.g. by hand) always sync,
  but still extend the chain. The guard reads `oban_jobs` itself (ignoring
  skip-completions, so no-op ticks never keep the gate shut) — completed
  rows survive 7 days under the pruner config, so no extra state table is
  needed. Scheduled rows are never pruned, so a healthy
  chain is permanent; if a misconfig exhausts retries and the row is
  discarded, `ImportBootTick` and the nightly call re-seed it.

  Before anything runs, jobs **cancel** (rather than complete) when any
  leaderboard references Sheets but GSS has no service-account credentials —
  a misconfigured deploy surfaces as a cancelled job pointing at
  `docs/secrets.md`, never as a clean-looking run that imported nothing.
  Cancels don't trip the freshness gate, and the cancel branch still
  extends the chain (5 minutes out), so the retry happens once
  credentials exist even on an otherwise idle machine.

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

  @worker Enum.join(Module.split(__MODULE__), ".")
  @tick_coalesce_seconds 60
  @refresh_window_minutes 30
  @cancel_retry_seconds 300
  @imported_topic "sheets:imported"

  @missing_credentials """
  Google Sheets credentials are not configured: set the GOOGLE_SERVICE_ACCOUNT_JSON \
  environment variable, or (in dev) create config/google_api_keys/service_account.json \
  — see docs/secrets.md\
  """

  @doc """
  Enqueues a gated import tick (skips at perform time if the data is
  already fresh). Options: `:delay` (seconds, default 0) and `:tags`.
  Identical ticks within a minute collapse to one job, covering boot
  storms and chain/floor/manual overlap.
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

  @doc """
  The rolling freshness window in **seconds**: reads inside it never
  trigger a re-import. Tuning this trades Sheets/DB churn against how
  current busy boards feel.
  """
  @spec refresh_window_seconds() :: pos_integer()
  def refresh_window_seconds, do: @refresh_window_minutes * 60

  @impl true
  def perform(%Oban.Job{args: args} = job) do
    cond do
      sheets_pending?() && !gss_configured?() ->
        Logger.error("[Sheets.Import] #{@missing_credentials}")
        extend_chain(@cancel_retry_seconds)
        {:cancel, @missing_credentials}

      Map.get(args, "gated") && fresh?() ->
        mark_skipped(job)
        extend_chain(refresh_window_seconds())
        {:ok, %{skipped: :fresh}}

      true ->
        summary = Import.sync_all([])
        Logger.info("[Sheets.Import] run complete: #{summarize(summary)}")
        Phoenix.PubSub.broadcast(Rinshan.PubSub, @imported_topic, __MODULE__)
        extend_chain(refresh_window_seconds())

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

  # The chain: every completed perform leaves exactly one pending future
  # tick behind. A crash before this line is still chain-safe — Oban
  # retries are themselves durable scheduled rows for the same job.
  defp extend_chain(delay_seconds) do
    case schedule_gated_tick(delay: delay_seconds, tags: ["chain"]) do
      {:ok, _job} ->
        :ok

      {:error, reason} ->
        # a dead repo means this perform could not have succeeded anyway;
        # boot ticks and the nightly call re-seed the chain
        Logger.warning("[Sheets.Import] chain re-enqueue failed: #{inspect(reason)}")
        :ok
    end
  end

  # Skip-completions would otherwise satisfy fresh?() forever (Oban's
  # scheduler ticks are rows too); stamp meta so the gate only sees syncs.
  # Safe to merge-and-write wholesale: nothing else mutates a tick's meta
  # between insert and completion.
  defp mark_skipped(%Oban.Job{id: nil}), do: :ok

  defp mark_skipped(%Oban.Job{id: id} = job) do
    Repo.update_all(
      from(j in Job, where: j.id == ^id),
      set: [meta: Map.put(job.meta || %{}, "skipped", "fresh")]
    )

    :ok
  end

  defp sheets_pending? do
    Repo.exists?(from(l in Leaderboard, where: not is_nil(l.sheets_id)))
  end

  # Mirrors GSS's own auth resolution (:token_generator, :goth, :source, :json).
  defp gss_configured?, do: GSS.Auth.configured?()

  @doc """
  Whether an `ImportWorker` run completed within the refresh window.
  Rows whose perform self-marked `meta.skipped` are excluded — otherwise
  the chain's own no-op ticks would keep the gate shut forever.
  `now` is injectable for deterministic tests.
  """
  @spec fresh?(DateTime.t()) :: boolean()
  def fresh?(now \\ DateTime.utc_now()) do
    threshold = DateTime.add(now, -@refresh_window_minutes, :minute)

    Job
    |> where([j], j.worker == ^@worker)
    |> where([j], j.state == "completed")
    |> where([j], fragment("(? ->> 'skipped') is null", j.meta))
    |> where([j], j.completed_at >= ^threshold)
    |> Repo.exists?()
  end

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
