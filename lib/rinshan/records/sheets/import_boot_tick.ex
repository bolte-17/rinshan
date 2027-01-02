defmodule Rinshan.Records.Sheets.ImportBootTick do
  @moduledoc """
  Enqueues one gated `Rinshan.Records.Sheets.ImportWorker` tick shortly
  after each application boot.

  Fly autostop only counts proxy-visible connections: a chain row gone due
  during downtime already executes seconds after any boot or resume, but
  this task covers the gap where **no chain row exists** — first deploy,
  a discarded-then-pruned chain, or a manual `Oban` table poke. Every boot
  unconditionally seeds one, and the unique key folds it into a pending
  chain if one turned out to exist.

  The inserted job is gated (skips when the last completed import is
  within `ImportWorker.refresh_window_seconds/0`), scheduled 15s out, and
  deduplicated within a short window, so restart loops and boot storms
  collapse to one tick. It is skipped
  entirely under Oban's `:testing` mode (i.e. the test environment) and
  can be silenced with `config :rinshan, :boot_import_tick, false`.

  If the machine dies before the job runs, the row survives in Postgres
  and any later boot drains it; worst case is one extra visit.
  """

  use Task, restart: :transient

  require Logger

  alias Rinshan.Records.Sheets.ImportWorker

  @startup_delay_seconds 15

  def start_link(_opts) do
    Task.start_link(__MODULE__, :run, [])
  end

  @doc false
  def run do
    if enabled?() do
      try do
        {:ok, _job} =
          ImportWorker.schedule_gated_tick(delay: @startup_delay_seconds, tags: ["boot"])

        :ok
      rescue
        error ->
          # a cold-repo race or transient DB blip must never take the app
          # down; the nightly floor call and future boots still cover it
          Logger.warning("[Sheets.Import] boot tick failed: #{inspect(error)}")
          :ok
      end
    else
      :ok
    end
  end

  defp enabled? do
    Application.get_env(:rinshan, :boot_import_tick, true) &&
      Application.get_env(:rinshan, Oban)[:testing] == nil
  end
end
