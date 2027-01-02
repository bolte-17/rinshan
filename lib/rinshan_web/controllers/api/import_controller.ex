defmodule RinshanWeb.API.ImportController do
  @moduledoc """
  Daily floor for the Sheets import: enqueues a gated tick (which extends
  the self-scheduling `ImportWorker` chain), guaranteeing the 1-6pm keying
  window lands just after 6pm Eastern even if nobody visits. The gate
  makes it a no-op when the chain already synced. See the Oban section of
  `docs/dev-notes.md`.
  """
  use RinshanWeb, :controller

  require Logger

  alias Rinshan.Records.Sheets.ImportWorker

  def create(conn, _params) do
    case ImportWorker.schedule_gated_tick(tags: ["external"]) do
      # on unique conflict the basic engine returns the pending job with
      # `conflict?` set, distinguishing "already queued" from "fresh insert"
      {:ok, %Oban.Job{} = job} ->
        status = if job.conflict?, do: "coalesced", else: "queued"

        conn
        |> put_status(:accepted)
        |> json(%{data: %{status: status, job_id: job.id}})

      {:error, reason} ->
        Logger.error("[API.Import] failed to enqueue gated tick: #{inspect(reason)}")

        conn
        |> put_status(:service_unavailable)
        |> json(%{errors: %{detail: "Import tick could not be enqueued"}})
    end
  end
end
