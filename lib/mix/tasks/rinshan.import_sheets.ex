defmodule Mix.Tasks.Rinshan.ImportSheets do
  use Mix.Task

  @shortdoc "Import leaderboard players and games from Google Sheets"

  @moduledoc """
  Imports leaderboard data from the linked Google Sheets workbooks.

      mix rinshan.import_sheets                       # all supported leaderboards
      mix rinshan.import_sheets --leaderboard club-2026
      mix rinshan.import_sheets --dry-run

  Re-running is safe: games already recorded (matched by played time within
  the leaderboard) are skipped, and existing players keep their names.
  """

  alias Rinshan.Records
  alias Rinshan.Records.Sheets.Import

  @impl true
  def run(args) do
    Mix.Task.run("app.start")

    {parsed, _, _} =
      OptionParser.parse(args, switches: [leaderboard: :string, dry_run: :boolean])

    opts = if parsed[:dry_run], do: [dry_run: true], else: []

    case parsed[:leaderboard] do
      nil -> print_all(Import.sync_all(opts))
      slug -> print_one(slug, opts)
    end
  end

  defp print_one(slug, opts) do
    case Records.get_leaderboard_by_slug(slug) do
      nil ->
        Mix.raise("no leaderboard with slug #{inspect(slug)}")

      leaderboard ->
        case Import.sync_leaderboard(leaderboard, opts) do
          {:ok, summary} ->
            IO.puts(format_line(leaderboard.name, summary))
            print_rating_refreshes(summary[:rating_refreshes])

          {:error, reason} ->
            Mix.raise("import failed for #{leaderboard.name}: #{inspect(reason)}")
        end
    end
  end

  defp print_all(%{players: players, leaderboards: summaries, rating_refreshes: rating_refreshes}) do
    IO.puts("players: created=#{players.players_created} updated=#{players.players_updated}")

    for {name, counts} <- summaries do
      IO.puts(format_line(name, counts))
    end

    print_rating_refreshes(rating_refreshes)
  end

  defp print_rating_refreshes(nil), do: print_rating_refreshes([])

  defp print_rating_refreshes([]), do: :ok

  defp print_rating_refreshes(player_counts) do
    IO.puts("rating rating_refreshes scheduled: #{Enum.join(player_counts, ", ")}")
  end

  defp format_line(name, %{games_inserted: inserted} = counts) do
    games =
      "games: inserted=#{inserted} skipped=#{counts.games_skipped} failed=#{counts.games_failed}"

    case counts do
      %{players_created: created, players_updated: updated} ->
        "  #{name}\tplayers: created=#{created} updated=#{updated}\t#{games}"

      _ ->
        "  #{name}\t#{games}"
    end
  end
end
