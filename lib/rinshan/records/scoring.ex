defmodule Rinshan.Records.Scoring do
  @moduledoc """
  Core scoring rules for finishing a riichi mahjong game under a `Ruleset`:
  placements, uma, and final scores derived from raw end-of-game points.

  This module knows nothing about spreadsheets or the database - it turns
  raw-score game entries into authoritative expectations and reports where a
  caller's recorded values disagree.

  ## Placement and uma

  Players rank by final raw points, descending. Equal points form a tie and
  the `ruleset.tiebreaker` decides what happens:

  * `:split_uma` - tied players keep the same (shared first-position) rank
    and pool the uma of the rank span they occupy, e.g. two players tied for
    3rd/4th under uma `[12, 4, -4, -12]` each receive `(-4 + -12) / 2`.
  * `:headbump` - the tie is broken by initial seat order, east before south
    before west before north; the tied players take the distinct placements
    and plain per-rank uma. Verifying this requires seats; a tie whose
    entries lack seats yields an `:unresolvable_tiebreak` discrepancy
    instead of a guess.

  All uma values scale by the number of rounds (a hanchan pays double).

  ## The integer uma invariant

  Ruleset uma tables are designed so every contiguous tie span pools to a
  whole number of final-score points; `Rinshan.Records.ScoringTest` asserts
  this for all shipped tables. A ruleset edit that breaks the invariant
  yields a `{:fractional_uma, keys, exact}` discrepancy: the exact rational
  is used for expectations, `Rinshan.Records.Sheets.PerPlayer` warns, and
  the integer `scores.uma` column stores the rounded value while
  `plus_minus_tenths` stays authoritative. See `docs/dev-notes.md` before
  introducing tables (or floating-uma style rules) that pool to fractions.

  ## Final scores

  The club's leaderboard convention (verified against the 2026 sheets) is

      final = (raw - start) / 1000 + uma + penalty

  which in the stored tenths units is

      tenths = (raw - start) / 100 + (uma + penalty) * 10

  with chombo penalties recorded as negative final-unit values (usually
  `-10` each), netted separately from the raw table points.

  ## Consumers

  * `Rinshan.Records.Sheets.PerPlayer` audits sheet-supplied values and
    warns on discrepancies while keeping the sheet as source of truth.
  * The 2024/2025 pivoted sheets (`PerGame`) lack seats, so that importer
    trusts declared placements and uses only the `uma_at/4` /
    `final_tenths/5` primitives.
  * `Records.record_game/2` and the game API are intended to graduate from
    trusting caller-supplied totals to computing/validating with this
    module (tracked in `docs/dev-notes.md`).
  """

  alias Rinshan.Records.{Ruleset, Seat}

  @typedoc """
  One player's recorded result in a game. `player_key` is opaque to scoring
  (a Discord handle, player id, etc.). The optional `placement`, `uma`,
  `penalty`, and `final_tenths` fields are the caller's declared values,
  consulted only when auditing for discrepancies.
  """
  @type entry :: %{
          required(:player_key) => term(),
          required(:points) => integer() | nil,
          optional(:seat) => atom() | nil,
          optional(:placement) => integer() | nil,
          optional(:uma) => integer() | nil,
          optional(:penalty) => integer() | nil,
          optional(:final_tenths) => integer() | nil
        }

  @type resolved :: %{
          player_key: term(),
          points: integer() | nil,
          seat: atom() | nil,
          placement: integer() | nil,
          # float only on the defensive fractional-uma path (see dev-notes)
          uma: integer() | float() | nil,
          penalty: integer(),
          final_tenths: integer() | nil,
          declared: entry()
        }

  @type discrepancy ::
          {:placement, term(), integer() | nil, integer() | nil}
          | {:uma, term(), number() | nil, number() | nil}
          | {:final, term(), integer(), integer()}
          | {:missing_points, term()}
          | {:unresolvable_tiebreak, [term()]}
          | {:fractional_uma, [term()], number()}

  @doc """
  Reviews a full game: resolves placements and expected uma/finals for every
  entry and lists where the caller's declared values disagree.

  Each result contains:

  * `:placement`, `:uma` - expected values from the raw points and tie rules
    (`nil` when not derivable)
  * `:penalty` - the declared penalty, defaulting to 0
  * `:final_tenths` - expected final, using the **expected** uma (falling
    back to the declared one only where no expectation is derivable) and
    the declared penalty
  * `:declared` - the caller's original entry
  """
  @spec review(Ruleset.t(), pos_integer(), pos_integer(), [entry]) ::
          %{results: [resolved()], discrepancies: [discrepancy()]}
  def review(%Ruleset{} = ruleset, player_count, rounds, entries)
      when player_count in [3, 4] and is_integer(rounds) and rounds >= 1 and is_list(entries) do
    base_uma = uma_list(ruleset, player_count)
    {scored, unscored} = Enum.split_with(entries, fn e -> is_integer(e.points) end)

    {results, tiebreak_discs} =
      scored
      |> group_spans()
      |> Enum.flat_map_reduce([], fn span, discs ->
        resolve_span(span, ruleset, base_uma, player_count, rounds, discs)
      end)

    missing = Enum.map(unscored, fn e -> {:missing_points, e.player_key} end)

    discrepancies =
      missing ++
        tiebreak_discs ++ Enum.flat_map(results, &value_discrepancies(&1, ruleset, player_count))

    results =
      results ++
        Enum.map(unscored, fn entry ->
          base_result(entry, %{placement: nil, uma: nil, final_tenths: nil})
        end)

    %{results: order_results(results, entries), discrepancies: discrepancies}
  end

  def review(%Ruleset{} = ruleset, player_count, rounds, _entries) do
    raise ArgumentError,
          "Scoring.review/4 needs yonma or sanma games: player_count must be 3 or 4 " <>
            "and rounds a positive integer (got player_count #{inspect(player_count)}, " <>
            "rounds #{inspect(rounds)} for #{ruleset.name})"
  end

  defp order_results(results, entries) do
    by_key = Map.new(results, &{&1.player_key, &1})
    Enum.map(entries, &Map.fetch!(by_key, &1.player_key))
  end

  # [{span_start, [entries_sharing_points]}] in points-desc order
  defp group_spans(entries) do
    entries
    |> Enum.sort_by(& &1.points, :desc)
    |> do_group_spans(1, [])
  end

  defp do_group_spans([], _pos, acc), do: Enum.reverse(acc)

  defp do_group_spans([head | _] = entries, pos, acc) do
    {tied, rest} = Enum.split_while(entries, fn e -> e.points == head.points end)
    do_group_spans(rest, pos + length(tied), [{pos, tied} | acc])
  end

  defp resolve_span({pos, [entry]}, ruleset, base_uma, player_count, rounds, discs) do
    expected =
      case Enum.at(base_uma, pos - 1) do
        nil -> nil
        uma -> uma * rounds
      end

    result =
      entry
      |> base_result(%{placement: pos, uma: expected})
      |> with_final(ruleset, player_count, rounds)

    {[result], discs}
  end

  defp resolve_span({pos, tied}, ruleset, base_uma, player_count, rounds, discs) do
    case ruleset.tiebreaker do
      :split_uma ->
        count = length(tied)
        keys = Enum.map(tied, & &1.player_key)
        pooled = Enum.sum(Enum.slice(base_uma, pos - 1, count)) * rounds / count

        results =
          Enum.map(tied, fn entry ->
            entry
            |> base_result(%{placement: pos, uma: normalize(pooled)})
            |> with_final(ruleset, player_count, rounds)
          end)

        discs =
          if pooled == Float.round(pooled) do
            discs
          else
            [{:fractional_uma, keys, pooled} | discs]
          end

        {results, discs}

      :headbump ->
        if Enum.all?(tied, fn e -> e[:seat] in Seat.all() end) do
          results =
            tied
            |> Enum.sort_by(fn e -> Seat.rank(e.seat) end)
            |> Enum.with_index(pos)
            |> Enum.map(fn {entry, placement} ->
              entry
              |> base_result(%{
                placement: placement,
                uma: Enum.at(base_uma, placement - 1) * rounds
              })
              |> with_final(ruleset, player_count, rounds)
            end)

          {results, discs}
        else
          # Without initial seats the tie order can neither be checked nor
          # applied; expectations stay unset so value checks stand down.
          results =
            Enum.map(tied, fn entry ->
              base_result(entry, %{placement: nil, uma: nil, final_tenths: nil})
            end)

          keys = Enum.map(tied, & &1.player_key)
          {results, [{:unresolvable_tiebreak, keys} | discs]}
        end
    end
  end

  defp base_result(entry, expectations) do
    Map.merge(
      %{
        player_key: entry.player_key,
        points: entry.points,
        seat: entry[:seat],
        penalty: entry[:penalty] || 0,
        declared: entry
      },
      expectations
    )
  end

  defp normalize(value) do
    if value == Float.round(value), do: trunc(value), else: value
  end

  defp with_final(result, ruleset, player_count, _rounds) do
    uma = result.uma || result.declared[:uma] || 0

    final =
      if is_integer(result.points) do
        round(final_tenths(ruleset, player_count, result.points, uma, result.penalty))
      end

    Map.put(result, :final_tenths, final)
  end

  defp value_discrepancies(result, _ruleset, _player_count) do
    declared = result.declared

    checks = [
      {:placement, compare(result.placement, declared[:placement])},
      {:uma, compare(result.uma, declared[:uma])},
      {:final, compare(result.final_tenths, declared[:final_tenths], 0.5)}
    ]

    for {kind, {actual, expected}} <- checks do
      {kind, result.player_key, actual, expected}
    end
  end

  defp compare(expected, declared, tolerance \\ 0.001)

  defp compare(expected, declared, _tolerance) when is_nil(expected) or is_nil(declared), do: nil

  defp compare(expected, declared, tolerance) do
    if abs(expected - declared) > tolerance, do: {declared, expected}, else: nil
  end

  @doc """
  The ruleset uma for one placement: table value scaled by `rounds`.
  Returns `nil` for placements outside the table.
  """
  @spec uma_at(Ruleset.t(), pos_integer(), pos_integer(), integer() | nil) :: integer() | nil
  def uma_at(%Ruleset{} = ruleset, player_count, rounds, placement)
      when player_count in [3, 4] and is_integer(placement) and placement >= 1 do
    case ruleset |> uma_list(player_count) |> Enum.at(placement - 1) do
      nil -> nil
      uma -> uma * rounds
    end
  end

  def uma_at(%Ruleset{}, player_count, _rounds, _placement) when player_count not in [3, 4] do
    raise ArgumentError,
          "uma_at/4 requires a yonma or sanma player_count (3 or 4), got #{inspect(player_count)}"
  end

  def uma_at(%Ruleset{}, _player_count, _rounds, _placement), do: nil

  @doc """
  Final score in tenths (the `scores.plus_minus_tenths` unit):

      (raw - start) / 100 + (uma + penalty) * 10
  """
  @spec final_tenths(Ruleset.t(), pos_integer(), integer(), integer(), integer()) :: float()
  def final_tenths(ruleset, player_count, points, uma, penalty \\ 0)

  def final_tenths(%Ruleset{} = ruleset, player_count, points, uma, penalty)
      when player_count in [3, 4] do
    (points - starting_score(ruleset, player_count)) / 100 + (uma + penalty) * 10
  end

  def final_tenths(%Ruleset{}, player_count, _points, _uma, _penalty) do
    raise ArgumentError,
          "final_tenths/5 requires a yonma or sanma player_count (3 or 4), got " <>
            "#{inspect(player_count)}"
  end

  defp starting_score(ruleset, 4), do: ruleset.starting_score_4p
  defp starting_score(ruleset, 3), do: ruleset.starting_score_3p

  defp uma_list(ruleset, 4), do: ruleset.uma_4p
  defp uma_list(ruleset, 3), do: ruleset.uma_3p
end
