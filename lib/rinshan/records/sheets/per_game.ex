defmodule Rinshan.Records.Sheets.PerGame do
  @moduledoc """
  Import format where each game is one wide, pivoted row: the 2024/2025
  leaderboard sheets keep every result in a single `Raw Scores` tab with
  column groups per finishing placement (`1st Place`, `Score`,
  `1st # Chombo`, ...). The companion `Registry` tab carries the Discord
  handles behind those placements.

  ## Trust policy: placements are taken as given

  These sheets use `:headbump` tiebreaks but never recorded initial seats,
  so a tie's resolution cannot be re-derived after the fact — whoever
  entered the row already ordered the columns accordingly. This format
  therefore trusts the declared column placement and only applies the
  per-placement primitives from `Rinshan.Records.Scoring` (`uma_at/4`,
  `final_tenths/5`); unlike `PerPlayer` it never calls `Scoring.review/4`,
  whose tie resolution requires seat data we know is missing.

  Recorded scores are raw end-of-table points. Uma comes from the
  leaderboard's ruleset (scaled by rounds), and each chombo contributes a
  `-10` penalty — conventions verified against the sheet's own per-format
  score tabs for 2025.
  """

  @behaviour Rinshan.Records.Sheets.Format

  import Rinshan.Records.Sheets.ImportHelpers,
    only: [trim: 1, to_integer: 1, game_type: 1, parse_timestamp: 1, registry_from_rows: 1]

  alias Rinshan.Records.{Leaderboard, Ruleset, Scoring, Sheets}
  require Logger

  @raw_tab "Raw Scores"
  @registry_tab "Registry"

  @ordinals ["1st", "2nd", "3rd", "4th"]
  @score_keys ["score", "score_2", "score_3", "score_4"]
  @chombo_penalty -10

  @impl true
  def required_tabs, do: [@raw_tab, @registry_tab]

  @impl true
  def registry(%Leaderboard{sheets_id: sheets_id}) do
    with {:ok, rows} <- Sheets.fetch_sheet(sheets_id, @registry_tab) do
      {:ok, registry_from_rows(rows)}
    end
  end

  @impl true
  def games(%Leaderboard{} = leaderboard) do
    with {:ok, rows} <- Sheets.fetch_sheet(leaderboard.sheets_id, @raw_tab) do
      {:ok, games_from_rows(rows, leaderboard)}
    end
  end

  @doc """
  Builds `record_game/2` attrs from parsed `Raw Scores` rows. Rows that do
  not describe a complete, ordered game are skipped with a warning.
  """
  @spec games_from_rows([Sheets.row()], Leaderboard.t()) ::
          [Rinshan.Records.Sheets.Format.game_params()]
  def games_from_rows(rows, %Leaderboard{} = leaderboard) do
    ruleset = Ruleset.get(leaderboard.ruleset)

    for row <- rows,
        attrs = game_attrs(row, ruleset, leaderboard),
        attrs != nil,
        do: attrs
  end

  defp game_attrs(row, ruleset, leaderboard) do
    timestamp = trim(row["timestamp"])

    with {:ok, {player_count, rounds}} <- game_type(row["game_mode"]),
         {:ok, played_at} <- parse_timestamp(timestamp),
         {:ok, entries} <- slot_entries(row, player_count, timestamp, leaderboard),
         :ok <- ordered_scores(entries, timestamp, leaderboard) do
      scores = Enum.map(entries, &score_param(&1, ruleset, player_count, rounds))

      %{
        "played_at" => played_at,
        "rounds" => rounds,
        "player_count" => player_count,
        "leftover_points" => to_integer(row["leftover_points"]) || 0,
        "scores" => scores
      }
    else
      {:error, reason} ->
        Logger.warning(
          "[Sheets.PerGame] #{leaderboard.name}: skipping game #{timestamp}: #{inspect(reason)}"
        )

        nil
    end
  end

  # collects filled placement slots; the count must match the game mode
  # exactly and fill from 1st place up
  defp slot_entries(row, player_count, _timestamp, _leaderboard) do
    slots =
      @ordinals
      |> Enum.with_index(1)
      |> Enum.map(fn {ordinal, placement} ->
        handle = trim(row["#{ordinal}_place"])

        if handle in [nil, ""] do
          nil
        else
          %{
            placement: placement,
            handle: handle,
            points: to_integer(Map.get(row, Enum.at(@score_keys, placement - 1))),
            chombo_cell: trim(row["#{ordinal}_chombo"])
          }
        end
      end)
      |> Enum.reject(&is_nil/1)

    filled_placements = Enum.map(slots, & &1.placement)
    bad_chombo = Enum.find(slots, &unparseable_chombo?/1)

    cond do
      length(slots) != player_count ->
        {:error, {:slot_count_mismatch, expected: player_count, got: filled_placements}}

      filled_placements != Enum.to_list(1..player_count) ->
        {:error, {:unfilled_slot, filled_placements}}

      bad_chombo ->
        {:error,
         {:unparseable_chombo, bad_chombo.placement, bad_chombo.handle, bad_chombo.chombo_cell}}

      Enum.any?(slots, fn slot -> is_nil(slot.points) end) ->
        missing = for slot <- slots, is_nil(slot.points), do: slot.handle
        {:error, {:missing_points, missing}}

      true ->
        {:ok, slots}
    end
  end

  defp unparseable_chombo?(%{chombo_cell: cell}) when cell in [nil, ""], do: false
  defp unparseable_chombo?(%{chombo_cell: cell}), do: is_nil(to_integer(cell))

  # equal points are legitimate ties (resolved into column order by
  # headbump); only an actually inverted pair is suspicious
  defp ordered_scores(entries, timestamp, leaderboard) do
    case Enum.find(Enum.chunk_every(entries, 2, 1, :discard), fn [a, b] -> a.points < b.points end) do
      nil ->
        :ok

      [a, b] ->
        Logger.warning(
          "[Sheets.PerGame] #{leaderboard.name}: game at #{timestamp}: placement #{a.placement} " <>
            "(#{a.handle}, #{a.points}) scored below placement #{b.placement} " <>
            "(#{b.handle}, #{b.points})"
        )

        :ok
    end
  end

  defp score_param(slot, ruleset, player_count, rounds) do
    uma = Scoring.uma_at(ruleset, player_count, rounds, slot.placement) || 0
    penalty = @chombo_penalty * (to_integer(slot.chombo_cell) || 0)
    tenths = round(Scoring.final_tenths(ruleset, player_count, slot.points, uma, penalty))

    %{
      "points" => slot.points,
      "rank" => slot.placement,
      "uma" => uma,
      "penalty" => penalty,
      "plus_minus_tenths" => tenths,
      "player" => %{"discord_id" => slot.handle}
    }
  end
end
