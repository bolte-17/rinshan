defmodule Rinshan.Records.Sheets.Import do
  @moduledoc """
  Bulk importer from Google Sheets leaderboard workbooks into `Rinshan.Records`.

  Each leaderboard is handled by the `Rinshan.Records.Sheets.Format` module
  registered for its year (see `format_for/1`), and reads happen through the
  pooled GSS client. The importer is designed to be re-run daily or weekly:
  games already present (matched by `played_at` within a leaderboard) are
  skipped, and existing players are never renamed.

  ## Merge semantics

  * Registry entries are collected for every supported leaderboard and merged
    per Discord handle with the **later year winning** - but only within a
    single import run.
  * A player already in the database keeps its `name` untouched. Genuinely
    empty fields (e.g. `paid_through`) are filled in when the registry has an
    answer.
  * Games are inserted through `Rinshan.Records.record_game/3` with
    `skip_ratings: true`, inheriting its validations and player
    upsert/race handling. One bounded rating refresh is scheduled per
    touched player count at the end of the run (see
    `Rinshan.Records.Ratings.enqueue_refreshes/2`). Sheet score math is
    the source of truth; mismatches against ruleset-recomputed values surface
    as log warnings (see `Rinshan.Records.Sheets.PerPlayer`).
  """

  import Ecto.Query, warn: false
  require Logger

  alias Rinshan.Repo
  alias Rinshan.Records
  alias Rinshan.Records.{Game, Leaderboard, Player}
  alias Rinshan.Records.Ratings
  alias Rinshan.Records.Sheets
  alias Rinshan.Records.Sheets.Format
  alias Rinshan.Records.Sheets.PerGame
  alias Rinshan.Records.Sheets.PerPlayer

  @formats %{2024 => PerGame, 2025 => PerGame, 2026 => PerPlayer, 2027 => PerPlayer}

  @type merged_player :: %{
          discord_id: String.t(),
          name: String.t() | nil,
          paid_through: Date.t() | nil,
          year: integer()
        }

  @doc "The year => format module dispatch map."
  def formats, do: @formats

  @doc "Whether this leaderboard's sheet generation is importable today."
  @spec supported?(Leaderboard.t()) :: boolean()
  def supported?(%Leaderboard{year: year}), do: Map.has_key?(@formats, year)

  @spec format_for(Leaderboard.t()) :: module()
  def format_for(%Leaderboard{year: year} = leaderboard) do
    Map.get_lazy(@formats, year, fn ->
      raise ArgumentError,
            "no sheet import format registered for year #{inspect(year)} (#{leaderboard.name})"
    end)
  end

  @doc """
  Imports every supported leaderboard: one bulk player pass across all
  registries (later year wins), then games per leaderboard. Options:

  * `dry_run: true` - report what would change without touching the database.
  """
  @spec sync_all(Keyword.t()) :: %{
          players: map(),
          leaderboards: [{String.t(), map()}],
          rating_refreshes: [Ratings.player_count()]
        }
  def sync_all(opts \\ []) do
    leaderboards =
      Records.list_leaderboards()
      |> Enum.filter(&supported?/1)
      |> Enum.sort_by(&sort_key/1)

    merged =
      leaderboards
      |> Enum.flat_map(fn leaderboard ->
        case registry_entries(leaderboard) do
          {:ok, entries} ->
            Enum.map(entries, &{sort_key(leaderboard), &1})

          {:error, reason} ->
            log_registry_failure(leaderboard, reason)
            []
        end
      end)

    players = merged |> merge_registry() |> put_players(opts)

    summaries =
      Enum.map(leaderboards, fn leaderboard ->
        {leaderboard.name, put_games(leaderboard, games_for(leaderboard), opts)}
      end)

    rating_refreshes = summaries |> collect_bounds() |> Ratings.enqueue_refreshes(opts)

    %{players: players, leaderboards: summaries, rating_refreshes: rating_refreshes}
  end

  # earliest inserted played_at per player count across all boards of a run
  defp collect_bounds(summaries) do
    for {_name, %{refresh_bounds: bounds}} <- summaries, reduce: %{} do
      acc ->
        Map.merge(acc, bounds, fn _player_count, existing, newer ->
          if DateTime.compare(newer, existing) == :lt, do: newer, else: existing
        end)
    end
  end

  @doc """
  Imports a single leaderboard. Registry merging happens within this sheet
  only, and existing players are still never renamed.

  Returns `{:error, reason}` when the year has no format, the sheet is
  missing required tabs, or a format/database call raises or crashes -
  keeping the `{:ok, _} | {:error, _}` contract safe for schedulers and
  callers pattern-matching the result.
  """
  @spec sync_leaderboard(Leaderboard.t(), Keyword.t()) :: {:ok, map()} | {:error, term()}
  def sync_leaderboard(%Leaderboard{} = leaderboard, opts \\ []) do
    with {:ok, summary} <- do_sync_leaderboard(leaderboard, opts) do
      {:ok,
       Map.put(
         summary,
         :rating_refreshes,
         Ratings.enqueue_refreshes(summary.refresh_bounds, opts)
       )}
    end
  rescue
    error ->
      Logger.warning("[Sheets.Import] #{leaderboard.name}: sync raised: #{inspect(error)}")
      {:error, {:exception, error}}
  catch
    :exit, reason ->
      Logger.warning("[Sheets.Import] #{leaderboard.name}: sync crashed: #{inspect(reason)}")
      {:error, {:exit, reason}}
  end

  defp do_sync_leaderboard(%Leaderboard{} = leaderboard, opts) do
    with :ok <- require_supported(leaderboard),
         format = format_for(leaderboard),
         :ok <- Sheets.require_tabs(leaderboard.sheets_id, format.required_tabs()),
         {:ok, entries} <- format.registry(leaderboard),
         {:ok, game_attrs} <- format.games(leaderboard) do
      players =
        entries |> merge_registry_for(leaderboard) |> put_players(opts)

      {:ok, Map.merge(players, put_games(leaderboard, game_attrs, opts))}
    end
  end

  defp require_supported(%Leaderboard{year: year} = leaderboard) do
    if supported?(leaderboard), do: :ok, else: {:error, {:unsupported_year, year}}
  end

  defp registry_entries(%Leaderboard{} = leaderboard) do
    format_for(leaderboard).registry(leaderboard)
  rescue
    error ->
      Logger.warning(
        "[Sheets.Import] #{leaderboard.name}: registry read raised: #{inspect(error)}"
      )

      {:error, error}
  catch
    :exit, reason ->
      Logger.warning(
        "[Sheets.Import] #{leaderboard.name}: registry read crashed: #{inspect(reason)}"
      )

      {:error, {:exit, reason}}
  end

  defp games_for(%Leaderboard{} = leaderboard) do
    case format_for(leaderboard).games(leaderboard) do
      {:ok, game_attrs} ->
        game_attrs

      {:error, reason} ->
        Logger.warning(
          "[Sheets.Import] #{leaderboard.name}: games read failed: #{inspect(reason)}"
        )

        []
    end
  rescue
    error ->
      Logger.warning("[Sheets.Import] #{leaderboard.name}: games read raised: #{inspect(error)}")

      []
  catch
    :exit, reason ->
      Logger.warning(
        "[Sheets.Import] #{leaderboard.name}: games read crashed: #{inspect(reason)}"
      )

      []
  end

  defp log_registry_failure(leaderboard, reason) do
    Logger.warning("[Sheets.Import] #{leaderboard.name}: skipping registry: #{inspect(reason)}")
  end

  defp sort_key(%Leaderboard{year: year, id: id}), do: {year, id}

  @doc """
  Merged registry rows into one record per Discord handle. Entries must be
  `{sort_key, entry}` pairs ordered by ascending leaderboard year. A later
  year's registry overrides earlier names; boards sharing the same year
  are first-wins, so the seed order gives the main-season board primacy
  over its pre-season sibling (both sort before any later year).
  """
  @spec merge_registry([{term(), Format.registry_entry()}]) :: [merged_player()]
  def merge_registry(entries) do
    entries
    |> Enum.reduce(%{}, fn {{year, _id}, entry}, acc ->
      Map.update(acc, entry.discord_id, base_row(year, entry), &combine(&1, year, entry))
    end)
    |> Map.values()
  end

  @doc false
  def merge_registry_for(entries, %Leaderboard{} = leaderboard) do
    merge_registry(Enum.map(entries, &{sort_key(leaderboard), &1}))
  end

  defp base_row(year, entry) do
    %{
      discord_id: entry.discord_id,
      name: present(entry.name) && entry.name,
      paid_through: paid_through(year, entry),
      year: year
    }
  end

  defp combine(existing, year, entry) do
    newer_year? = year > existing.year

    %{
      discord_id: existing.discord_id,
      name: if(newer_year? and present(entry.name), do: entry.name, else: existing.name),
      paid_through: paid_through(year, entry) || existing.paid_through,
      year: max(existing.year, year)
    }
  end

  defp present(value) when is_binary(value), do: value != ""
  defp present(_), do: false

  defp paid_through(year, %{paid_membership: true}) when is_integer(year),
    do: Date.new!(year, 12, 31)

  defp paid_through(_year, _entry), do: nil

  @doc """
  Creates players from merged registry rows. Existing players keep their
  name; only a missing `paid_through` gets filled. Options: `dry_run`.
  """
  @spec put_players([merged_player()], Keyword.t()) ::
          %{players_created: non_neg_integer(), players_updated: non_neg_integer()}
  def put_players(rows, opts \\ []) do
    dry_run = Keyword.get(opts, :dry_run, false)

    Enum.reduce(rows, %{players_created: 0, players_updated: 0}, fn row, counts ->
      case Repo.get_by(Player, discord_id: row.discord_id) do
        nil ->
          if dry_run || create_player(row) == :ok do
            %{counts | players_created: counts.players_created + 1}
          else
            counts
          end

        %Player{} = player ->
          if fills_gap?(player, row) do
            unless dry_run do
              player |> Player.changeset(%{paid_through: row.paid_through}) |> Repo.update!()
            end

            %{counts | players_updated: counts.players_updated + 1}
          else
            counts
          end
      end
    end)
  end

  defp create_player(row) do
    %{
      name: row.name || row.discord_id,
      discord_id: row.discord_id,
      paid_through: row.paid_through
    }
    |> Records.create_player()
    |> case do
      {:ok, _player} ->
        :ok

      {:error, %Ecto.Changeset{} = changeset} ->
        Logger.warning(
          "[Sheets.Import] could not create player #{row.discord_id}: #{inspect(changeset.errors)}"
        )

        :error
    end
  end

  defp fills_gap?(%Player{paid_through: nil}, %{paid_through: %Date{}}), do: true
  defp fills_gap?(%Player{}, _row), do: false

  @doc """
  Inserts games built by a format module, skipping any whose `played_at` is
  already recorded for that leaderboard **or** already inserted earlier in
  this same batch (guards against duplicated `Games` tab rows).
  Options: `dry_run`.

  Games are inserted with `skip_ratings: true`: boards are processed
  one at a time, so inserts are not globally chronological and per-game
  inline rating would be wasted work. Callers feed the returned
  `:refresh_bounds` (earliest inserted `played_at` per player count) into
  `Rinshan.Records.Ratings.enqueue_refreshes/2` once the whole run ends.
  """
  @spec put_games(Leaderboard.t(), [Format.game_params()], Keyword.t()) ::
          %{
            games_inserted: non_neg_integer(),
            games_skipped: non_neg_integer(),
            games_failed: non_neg_integer(),
            refresh_bounds: %{Rinshan.Records.Ratings.player_count() => DateTime.t()}
          }
  def put_games(%Leaderboard{} = leaderboard, game_attrs_list, opts \\ []) do
    dry_run = Keyword.get(opts, :dry_run, false)
    seen = existing_played_at(leaderboard)

    {counts, _seen} =
      Enum.reduce(
        game_attrs_list,
        {%{games_inserted: 0, games_skipped: 0, games_failed: 0, refresh_bounds: %{}}, seen},
        fn attrs, {counts, seen} ->
          played_at = attrs["played_at"]

          cond do
            MapSet.member?(seen, played_at) ->
              {%{counts | games_skipped: counts.games_skipped + 1}, seen}

            dry_run ->
              counts = bump(counts, :games_inserted)
              {counts, MapSet.put(seen, played_at)}

            true ->
              case Records.record_game(leaderboard, attrs, skip_ratings: true) do
                {:ok, game} ->
                  counts =
                    counts
                    |> bump(:games_inserted)
                    |> track_refresh_bound(game, played_at)

                  {counts, MapSet.put(seen, played_at)}

                {:error, changeset} ->
                  log_game_failure(leaderboard, attrs, changeset)
                  {%{counts | games_failed: counts.games_failed + 1}, seen}
              end
          end
        end
      )

    counts
  end

  defp bump(counts, key), do: %{counts | key => Map.get(counts, key) + 1}

  defp track_refresh_bound(counts, %Game{player_count: player_count}, played_at) do
    bounds =
      Map.update(counts.refresh_bounds, player_count, played_at, fn existing ->
        if DateTime.compare(played_at, existing) == :lt, do: played_at, else: existing
      end)

    %{counts | refresh_bounds: bounds}
  end

  defp log_game_failure(leaderboard, attrs, changeset) do
    errors = Ecto.Changeset.traverse_errors(changeset, fn {msg, _opts} -> msg end)

    Logger.warning(
      "[Sheets.Import] #{leaderboard.name}: failed to import game at #{DateTime.to_iso8601(attrs["played_at"])}: " <>
        inspect(errors)
    )
  end

  defp existing_played_at(%Leaderboard{id: id}) do
    Game
    |> where([g], g.leaderboard_id == ^id)
    |> select([g], g.played_at)
    |> Repo.all()
    |> MapSet.new()
  end
end
