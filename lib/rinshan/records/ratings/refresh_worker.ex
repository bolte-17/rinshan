defmodule Rinshan.Records.Ratings.RefreshWorker do
  @moduledoc """
  Oban worker performing `Rinshan.Records.Ratings.refresh/2` asynchronously.

  Scheduled when a game is inserted out of chronological order (backfill via API)
  or once per touched player count at the end of a Sheets import run. Identical
  jobs coalesce for 30 seconds so import bursts and races don't pile up.
  """

  use Oban.Worker, queue: :ratings, max_attempts: 5

  require Logger

  alias Rinshan.Records.Ratings

  @player_counts [3, 4]
  @coalesce_window_seconds 30

  @doc """
  Enqueues a refresh of `player_count`, optionally bounded at `played_at`
  (incremental). Returns `{:error, :invalid_player_count}` for anything else.
  """
  @spec schedule(Ratings.player_count(), DateTime.t() | nil) ::
          {:ok, Oban.Job.t()} | {:error, term()}
  def schedule(player_count, played_at \\ nil)

  def schedule(player_count, played_at) when player_count in @player_counts do
    args =
      %{"player_count" => player_count}
      |> maybe_put_from(played_at)

    opts = [
      unique: [
        fields: [:args],
        period: @coalesce_window_seconds,
        states: [:available]
      ]
    ]

    Oban.insert(__MODULE__.new(args, opts))
  end

  def schedule(player_count, _played_at), do: {:error, {:invalid_player_count, player_count}}

  defp maybe_put_from(args, %DateTime{} = played_at),
    do: Map.put(args, "from", DateTime.to_iso8601(played_at))

  defp maybe_put_from(args, _nil), do: args

  @impl true
  def perform(%Oban.Job{args: %{"player_count" => player_count} = args})
      when player_count in @player_counts do
    summary = Ratings.refresh(player_count, from: parse_from(args["from"]))
    Logger.info("[Ratings] refresh #{inspect(summary)}")
    :ok
  end

  def perform(%Oban.Job{args: args}) do
    Logger.warning("[Ratings] discarding malformed refresh job: #{inspect(args)}")
    :ok
  end

  defp parse_from(nil), do: nil

  defp parse_from(iso8601) when is_binary(iso8601) do
    case DateTime.from_iso8601(iso8601) do
      {:ok, datetime, _offset} -> datetime
      _error -> nil
    end
  end
end
