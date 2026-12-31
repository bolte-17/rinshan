defmodule Rinshan.Records.Sheets.PerPlayer do
  @moduledoc """
  Import format where each player's result is its own detail row: the
  2026+ leaderboard sheets keep game metadata in the `Games` tab and one
  row per player-seat in the `Scores` tab, joined by the `Timestamp`
  string.

  The counterpart for the 2024/2025 seasons is `Rinshan.Records.Sheets.PerGame`
  (to be built), which reads the pivoted `Raw Scores` tab where one wide row
  covers an entire game.

  The `Scores` tab carries precomputed sheet math under an internal
  convention of

      final = (raw - start) / 1000 + uma + penalty

  All score derivation and auditing - placements, tie-aware uma (including
  `:split_uma` pooling and `:headbump` seat ordering), and final totals -
  lives in `Rinshan.Records.Scoring`. The sheet values are treated as the
  source of truth for historical data; anything that disagrees with a
  recomputed value only logs a warning.
  """

  @behaviour Rinshan.Records.Sheets.Format

  alias Rinshan.Records.{Leaderboard, Ruleset, Scoring, Seat, Sheets}
  require Logger

  @games_tab "Games"
  @scores_tab "Scores"
  @registry_tab "Registry"

  @player_counts %{"yonma" => 4, "sanma" => 3}
  @rounds %{"tonpuu" => 1, "hanchan" => 2}
  @local_time_zone "America/New_York"

  @impl true
  def required_tabs, do: [@games_tab, @scores_tab, @registry_tab]

  @impl true
  def registry(%Leaderboard{sheets_id: sheets_id}) do
    with {:ok, rows} <- Sheets.fetch_sheet(sheets_id, @registry_tab) do
      {:ok, registry_from_rows(rows)}
    end
  end

  @impl true
  def games(%Leaderboard{} = leaderboard) do
    with {:ok, game_rows} <- Sheets.fetch_sheet(leaderboard.sheets_id, @games_tab),
         {:ok, score_rows} <- Sheets.fetch_sheet(leaderboard.sheets_id, @scores_tab) do
      {:ok, games_from_rows(game_rows, score_rows, leaderboard)}
    end
  end

  @doc """
  Normalizes raw `Registry` tab rows (see `Rinshan.Records.Sheets.fetch_sheet/2`)
  into `registry_entry()` maps. Rows without a Discord handle are dropped.
  """
  @spec registry_from_rows([Sheets.row()]) :: [Rinshan.Records.Sheets.Format.registry_entry()]
  def registry_from_rows(rows) do
    rows
    |> Enum.map(&Map.new(&1, fn {key, value} -> {key, trim(value)} end))
    |> Enum.filter(& &1["discord_id"])
    |> Enum.map(fn row ->
      %{
        discord_id: row["discord_id"],
        name: row["name"],
        paid_membership: row["paid_membership"] == "yes"
      }
    end)
  end

  @doc """
  Builds `record_game/2` attrs from parsed `Games` and `Scores` rows.
  Game/score pairs that cannot form a complete game are skipped with a warning.
  """
  @spec games_from_rows([Sheets.row()], [Sheets.row()], Leaderboard.t()) ::
          [Rinshan.Records.Sheets.Format.game_params()]
  def games_from_rows(game_rows, score_rows, %Leaderboard{} = leaderboard) do
    ruleset = Ruleset.get(leaderboard.ruleset)
    scores_by_timestamp = Enum.group_by(score_rows, & &1["timestamp"])
    game_timestamps = MapSet.new(game_rows, & &1["timestamp"])

    warn_orphans(leaderboard, scores_by_timestamp, game_timestamps)

    for row <- game_rows,
        attrs = game_attrs(row, scores_by_timestamp, ruleset, leaderboard),
        attrs != nil,
        do: attrs
  end

  defp game_attrs(row, scores_by_timestamp, ruleset, leaderboard) do
    timestamp = trim(row["timestamp"])
    score_rows = Map.get(scores_by_timestamp, timestamp, [])

    with {:ok, {player_count, rounds}} <- game_type(row["game_type"]),
         {:ok, played_at} <- parse_timestamp(timestamp),
         :ok <- complete_game?(player_count, score_rows, timestamp, leaderboard) do
      entries = Enum.map(score_rows, &scoring_entry/1)
      review = Scoring.review(ruleset, player_count, rounds, entries)

      log_discrepancies(timestamp, review.results, review.discrepancies)

      scores = Enum.map(review.results, &score_param/1)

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
          "[Sheets.PerPlayer] #{leaderboard.name}: skipping game #{timestamp}: #{inspect(reason)}"
        )

        nil
    end
  end

  defp scoring_entry(row) do
    %{
      player_key: trim(row["discord_id"]),
      points: to_integer(row["raw_score"]),
      seat: seat(row["seat"]),
      placement: to_integer(row["placement"]),
      uma: to_integer(row["uma"]),
      penalty: to_integer(row["penalty"]),
      final_tenths: parse_final_tenths(row["final_score"])
    }
  end

  defp complete_game?(player_count, score_rows, timestamp, leaderboard) do
    case length(score_rows) do
      ^player_count ->
        :ok

      n ->
        {:error,
         {:score_count_mismatch,
          expected: player_count, got: n, timestamp: timestamp, leaderboard: leaderboard.name}}
    end
  end

  defp score_param(result) do
    declared = result.declared

    %{
      "seat" => result.seat && Seat.label(result.seat),
      "points" => result.points,
      "rank" => declared[:placement] || result.placement,
      "uma" => declared[:uma] || (result.uma && round(result.uma)) || 0,
      "penalty" => result.penalty,
      "plus_minus_tenths" => declared[:final_tenths] || result.final_tenths,
      "player" => %{"discord_id" => result.player_key}
    }
  end

  defp log_discrepancies(_timestamp, _results, []), do: :ok

  defp log_discrepancies(timestamp, results, discrepancies) do
    placements = Map.new(results, &{&1.player_key, &1.declared[:placement]})

    for discrepancy <- discrepancies do
      Logger.warning(
        "[Sheets.PerPlayer] game at #{timestamp}: #{describe(discrepancy, placements)}"
      )
    end
  end

  defp describe({:uma, key, actual, expected}, placements) do
    "uma #{actual} for placement #{inspect(placements[key])} does not match ruleset value #{expected}"
  end

  defp describe({:final, key, actual, expected}, _placements) do
    "final score for #{key} of #{actual / 10} does not match computed value #{expected / 10}"
  end

  defp describe({:placement, key, actual, expected}, _placements) do
    "placement #{actual} for #{key} does not match points order (expected #{inspect(expected)})"
  end

  defp describe({:missing_points, key}, _placements) do
    "missing raw score for #{key}, final score unchecked"
  end

  defp describe({:unresolvable_tiebreak, keys}, _placements) do
    "headbump tie between #{Enum.join(keys, ", ")} cannot be verified: initial seats missing"
  end

  defp describe({:fractional_uma, keys, value}, _placements) do
    "pooled tie uma #{inspect(value)} for #{Enum.join(keys, ", ")} is not an integer; " <>
      "scores.uma stores the rounded value (see docs/dev-notes.md)"
  end

  defp warn_orphans(leaderboard, scores_by_timestamp, game_timestamps) do
    orphaned =
      scores_by_timestamp
      |> Enum.reject(fn {timestamp, _rows} -> MapSet.member?(game_timestamps, timestamp) end)
      |> Enum.map(&elem(&1, 0))

    if orphaned != [] do
      Logger.warning(
        "[Sheets.PerPlayer] #{leaderboard.name}: #{length(orphaned)} score timestamps have no Games row: " <>
          Enum.join(orphaned, ", ")
      )
    end
  end

  defp game_type(nil), do: {:error, :missing_game_type}

  defp game_type(value) when is_binary(value) do
    case String.split(value) do
      [format, round] ->
        case {@player_counts[String.downcase(format)], @rounds[String.downcase(round)]} do
          {player_count, rounds}
          when is_integer(player_count) and is_integer(rounds) ->
            {:ok, {player_count, rounds}}

          _ ->
            {:error, {:unknown_game_type, value}}
        end

      _ ->
        {:error, {:unknown_game_type, value}}
    end
  end

  defp game_type(_value), do: {:error, :missing_game_type}

  defp parse_timestamp(nil), do: {:error, :missing_timestamp}

  defp parse_timestamp(%DateTime{} = datetime),
    do: {:ok, DateTime.shift_zone!(datetime, "Etc/UTC")}

  defp parse_timestamp(%NaiveDateTime{} = naive), do: {:ok, to_utc(naive)}

  defp parse_timestamp(value) when is_binary(value) do
    case NaiveDateTime.from_iso8601(value) do
      {:ok, naive} -> {:ok, to_utc(naive)}
      {:error, _} -> {:error, {:bad_timestamp, value}}
    end
  end

  defp parse_timestamp(value), do: {:error, {:bad_timestamp, inspect(value)}}

  defp to_utc(naive) do
    naive
    |> DateTime.from_naive!(@local_time_zone)
    |> DateTime.shift_zone!("Etc/UTC")
  end

  defp seat(value), do: Seat.from_label(value)

  defp parse_final_tenths(nil), do: nil

  defp parse_final_tenths(value) when is_binary(value) do
    case Float.parse(trim(value)) do
      {float, _rest} -> round(float * 10)
      :error -> nil
    end
  end

  defp parse_final_tenths(_), do: nil

  defp to_integer(nil), do: nil
  defp to_integer(value) when is_integer(value), do: value

  defp to_integer(value) when is_binary(value) do
    case Integer.parse(trim(value)) do
      {int, _} -> int
      :error -> nil
    end
  end

  defp to_integer(_), do: nil

  defp trim(nil), do: nil
  defp trim(value) when is_binary(value), do: String.trim(value)
  defp trim(value), do: value
end
