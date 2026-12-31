defmodule Mix.Tasks.Rinshan.ReplayRatings do
  use Mix.Task

  @shortdoc "Recompute OpenSkill rating chains from game history"

  @moduledoc """
  Walks recorded games in chronological order and rewrites `skill_mu` /
  `skill_sigma` on their scores (see `Rinshan.Records.Ratings.replay/2`).

      mix rinshan.replay_ratings                              # both divisions, full
      mix rinshan.replay_ratings --division 3
      mix rinshan.replay_ratings --division 4 --from 2026-10-01T00:00:00Z

  Idempotent and only writes changed rows; use it after manual database
  edits or to backfill ratings for previously imported games. `--from`
  skips older games but still requires their ratings to exist - otherwise
  a full replay runs anyway.
  """

  alias Rinshan.Records.Ratings

  @impl true
  def run(args) do
    Mix.Task.run("app.start")

    {parsed, _, _} =
      OptionParser.parse(args,
        switches: [division: :integer, from: :string],
        aliases: [d: :division, f: :from]
      )

    divisions = if parsed[:division], do: [parsed[:division]], else: Ratings.divisions()
    from = parse_from(parsed[:from])

    for division <- divisions do
      summary = Ratings.replay(division, from: from)

      IO.puts(
        "division #{division}: mode=#{summary.mode} " <>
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
