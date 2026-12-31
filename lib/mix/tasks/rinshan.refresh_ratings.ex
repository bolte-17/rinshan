defmodule Mix.Tasks.Rinshan.RefreshRatings do
  use Mix.Task

  @shortdoc "Re-derive OpenSkill ratings from game history"

  @moduledoc """
  Walks recorded games in chronological order and rewrites `skill_mu` /
  `skill_sigma` on their scores (see `Rinshan.Records.Ratings.refresh/2`).

      mix rinshan.refresh_ratings                              # both player counts, full
      mix rinshan.refresh_ratings --player-count 3
      mix rinshan.refresh_ratings --player-count 4 --from 2026-10-01T00:00:00Z

  Idempotent and only writes changed rows; use it after manual database
  edits or to backfill ratings for previously imported games. `--from`
  skips older games but still requires their ratings to exist - otherwise
  a full refresh runs anyway.
  """

  alias Rinshan.Records.Ratings

  @impl true
  def run(args) do
    Mix.Task.run("app.start")

    {parsed, _, _} =
      OptionParser.parse(args,
        switches: [player_count: :integer, from: :string],
        aliases: [c: :player_count, f: :from]
      )

    player_counts =
      if parsed[:player_count], do: [parsed[:player_count]], else: Ratings.player_counts()

    from = parse_from(parsed[:from])

    for player_count <- player_counts do
      summary = Ratings.refresh(player_count, from: from)

      IO.puts(
        "player count #{player_count}: scope=#{summary.scope} " <>
          "games=#{summary.games} updated=#{summary.updated}"
      )
    end

    :ok
  end

  defp parse_from(nil), do: nil

  defp parse_from(iso8601) do
    case DateTime.from_iso8601(iso8601) do
      {:ok, datetime, _offset} -> datetime
      {:error, reason} -> Mix.raise("invalid --from timestamp: #{reason}")
    end
  end
end
