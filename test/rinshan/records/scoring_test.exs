defmodule Rinshan.Records.ScoringTest do
  use ExUnit.Case, async: true

  alias Rinshan.Records.{Ruleset, Scoring}

  @qcr_2026 Ruleset.get(:qcr_2026)
  @mjs Ruleset.get(:mjs)

  defp result_for(review, key) do
    Enum.find(review.results, &(&1.player_key == key))
  end

  describe "review/4 without ties" do
    test "resolves placements and round-scaled uma from raw points" do
      # a clean yonma tonpuu game (four distinct point totals)
      entries = [
        %{
          player_key: "mia",
          points: 25400,
          seat: :east,
          placement: 2,
          uma: 4,
          penalty: 0,
          final_tenths: 44
        },
        %{
          player_key: "noah",
          points: 24200,
          seat: :south,
          placement: 3,
          uma: -4,
          penalty: 0,
          final_tenths: -48
        },
        %{
          player_key: "olivia",
          points: 15800,
          seat: :west,
          placement: 4,
          uma: -12,
          penalty: 0,
          final_tenths: -212
        },
        %{
          player_key: "liam",
          points: 34600,
          seat: :north,
          placement: 1,
          uma: 12,
          penalty: 0,
          final_tenths: 216
        }
      ]

      review = Scoring.review(@qcr_2026, 4, 1, entries)

      assert review.discrepancies == []
      assert result_for(review, "mia").placement == 2
      assert result_for(review, "liam").uma == 12
      # results preserve caller order
      assert Enum.map(review.results, & &1.player_key) == Enum.map(entries, & &1.player_key)
    end

    test "hanchan doubles the uma table" do
      entries = [
        %{player_key: "a", points: 40000},
        %{player_key: "b", points: 30000},
        %{player_key: "c", points: 20000},
        %{player_key: "d", points: 10000}
      ]

      review = Scoring.review(@qcr_2026, 4, 2, entries)

      assert Enum.map(review.results, &{&1.placement, &1.uma}) == [
               {1, 24},
               {2, 8},
               {3, -8},
               {4, -24}
             ]

      assert review.discrepancies == []
    end

    test "declared values that disagree are reported" do
      entries = [
        %{player_key: "wrong", points: 30000, placement: 2, uma: 3, final_tenths: -999},
        %{player_key: "right", points: 20000},
        %{player_key: "lower", points: 10000}
      ]

      review = Scoring.review(@qcr_2026, 3, 1, entries)

      assert {:placement, "wrong", 2, 1} in review.discrepancies
      assert {:uma, "wrong", 3, 12} in review.discrepancies
      assert {:final, "wrong", -999, 70} in review.discrepancies
    end
  end

  describe "review/4 with :split_uma ties" do
    test "tied players share placement and pooled uma (hanchan 3rd/4th tie)" do
      game = [
        %{
          player_key: "emma",
          points: 14000,
          seat: :east,
          placement: 3,
          uma: -16,
          penalty: 0,
          final_tenths: -270
        },
        %{
          player_key: "lucas",
          points: 34000,
          seat: :south,
          placement: 2,
          uma: 8,
          penalty: 0,
          final_tenths: 170
        },
        %{
          player_key: "mia",
          points: 38000,
          seat: :west,
          placement: 1,
          uma: 24,
          penalty: 0,
          final_tenths: 370
        },
        %{
          player_key: "ava",
          points: 14000,
          seat: :north,
          placement: 3,
          uma: -16,
          penalty: 0,
          final_tenths: -270
        }
        # -16 == (-8 + -24) / 2 pooled for the 3rd/4th span, doubled for hanchan
      ]

      review = Scoring.review(@qcr_2026, 4, 2, game)

      assert review.discrepancies == []
      assert result_for(review, "emma").uma == -16
      assert result_for(review, "emma").placement == 3
      assert result_for(review, "ava").placement == 3
    end

    test "all-tied game pools the whole table" do
      entries = for key <- ~w(a b c d), do: %{player_key: key, points: 25000}
      review = Scoring.review(@qcr_2026, 4, 2, entries)

      assert Enum.map(review.results, & &1.uma) == [0, 0, 0, 0]
      assert Enum.map(review.results, & &1.placement) == [1, 1, 1, 1]
    end
  end

  describe "review/4 with :headbump ties" do
    test "tied players rank by initial seat order" do
      # mjs ruleset: uma [15, 5, -5, -15]; east/south tied for 2nd/3rd
      entries = [
        %{player_key: "top", points: 40000},
        %{player_key: "e", points: 20000, seat: :east, placement: 2, uma: 5},
        %{player_key: "s", points: 20000, seat: :south, placement: 3, uma: -5},
        %{player_key: "low", points: 10000}
      ]

      review = Scoring.review(@mjs, 4, 1, entries)

      assert review.discrepancies == []
      assert result_for(review, "e").placement == 2
      assert result_for(review, "s").placement == 3
      assert result_for(review, "e").uma == 5
      assert result_for(review, "s").uma == -5
    end

    test "tie resolved against seat order is flagged" do
      entries = [
        %{player_key: "e", points: 20000, seat: :east, placement: 2, uma: -5},
        %{player_key: "s", points: 20000, seat: :south, placement: 1, uma: 5}
      ]

      review = Scoring.review(@mjs, 4, 1, entries)

      assert {:placement, "e", 2, 1} in review.discrepancies
      assert {:placement, "s", 1, 2} in review.discrepancies
      assert {:uma, "e", -5, 15} in review.discrepancies
    end

    test "ties without seats cannot be verified" do
      entries = [
        %{player_key: "a", points: 20000, placement: 1, uma: 15},
        %{player_key: "b", points: 20000, placement: 2, uma: 5}
      ]

      review = Scoring.review(@mjs, 4, 1, entries)

      assert review.discrepancies == [{:unresolvable_tiebreak, ["a", "b"]}]
      assert result_for(review, "a").placement == nil
      assert result_for(review, "b").uma == nil
    end
  end

  describe "review/4 edge cases" do
    test "nil points are reported and skipped" do
      entries = [
        %{player_key: "broken", points: nil, final_tenths: 10},
        %{player_key: "fine", points: 30000}
      ]

      review = Scoring.review(@qcr_2026, 4, 1, entries)

      assert review.discrepancies == [{:missing_points, "broken"}]
      assert result_for(review, "broken").final_tenths == nil
      assert result_for(review, "fine").placement == 1
    end

    test "expected final nets the declared penalty and uma" do
      # sanma hanchan shape mirroring a chombo game: middle player at 45300,
      # uma 0, penalty -10 -> final 0.3
      entries = [
        %{player_key: "kai", points: 60000, placement: 1, uma: 24, final_tenths: 490},
        %{
          player_key: "lena",
          points: 45300,
          seat: :south,
          placement: 2,
          penalty: -10,
          uma: 0,
          final_tenths: 3
        },
        %{player_key: "theo", points: -300, placement: 3, uma: -24, final_tenths: -593}
      ]

      review = Scoring.review(@qcr_2026, 3, 2, entries)

      assert result_for(review, "lena").final_tenths == 3
      assert review.discrepancies == []
    end
  end

  describe "primitives" do
    test "uma_at/4 scales by rounds and bounds-checks placements" do
      assert Scoring.uma_at(@qcr_2026, 4, 2, 1) == 24
      assert Scoring.uma_at(@qcr_2026, 3, 2, 3) == -24
      assert Scoring.uma_at(@qcr_2026, 4, 1, 0) == nil
      assert Scoring.uma_at(@qcr_2026, 4, 1, 9) == nil
      assert Scoring.uma_at(@qcr_2026, 4, 1, nil) == nil
    end

    test "final_tenths/5 implements the club formula" do
      assert Scoring.final_tenths(@qcr_2026, 4, 25400, 4, 0) == 44.0
      assert Scoring.final_tenths(@qcr_2026, 4, 25400, 4, -10) == -56.0
      assert Scoring.final_tenths(@qcr_2026, 3, 82400, 24, -10) == 614.0
    end

    test "domain guards reject out-of-domain games with clear errors" do
      assert_raise ArgumentError, fn -> Scoring.review(@qcr_2026, 5, 1, []) end
      assert_raise ArgumentError, fn -> Scoring.review(@qcr_2026, 4, 0, []) end
      assert_raise ArgumentError, fn -> Scoring.uma_at(@qcr_2026, 2, 1, 1) end
      assert_raise ArgumentError, fn -> Scoring.final_tenths(@qcr_2026, 2, 30000, 0) end
    end
  end

  describe "integer pooling invariant" do
    test "every shipped ruleset pools every tie span to a whole integer" do
      keys = Ruleset.versions() ++ [:mjs]

      violations =
        for key <- keys,
            ruleset = Ruleset.get(key),
            ruleset.tiebreaker == :split_uma,
            {count, table} <- [{3, ruleset.uma_3p}, {4, ruleset.uma_4p}],
            rounds <- [1, 2],
            width <- 2..count,
            start <- 0..(count - width) do
          pooled = Enum.sum(Enum.slice(table, start, width)) * rounds / width

          if pooled == Float.round(pooled),
            do: nil,
            else: {key, count, rounds, start, width, pooled}
        end
        |> Enum.reject(&is_nil/1)

      assert violations == []
    end

    test "wrc_2025 sanma stays even-divisible (16/0/-16, not 15/0/-15)" do
      assert %Ruleset{uma_3p: [16, 0, -16], tiebreaker: :split_uma} = Ruleset.get(:wrc_2025)
    end
  end

  describe "three-way ties" do
    test "split_uma pools the full span (qcr_2026 hanchan, 2nd-4th tie)" do
      # pooled = (8 + -8 + -24) * 2 / 3 = -16? no: table [12,4,-4,-12] *2 =
      # [24,8,-8,-24]; span 2..4 sum = 8 - 8 - 24 = -24; /3 = -8 each
      entries = [
        %{player_key: "kai", points: 50000, placement: 1, uma: 24, final_tenths: 490},
        %{player_key: "lena", points: 20000, placement: 2, uma: -8, final_tenths: -130},
        %{player_key: "theo", points: 20000, placement: 2, uma: -8, final_tenths: -130},
        %{player_key: "nina", points: 20000, placement: 2, uma: -8, final_tenths: -130}
      ]

      review = Scoring.review(@qcr_2026, 4, 2, entries)

      assert Enum.map(review.results, &{&1.placement, &1.uma}) == [
               {1, 24},
               {2, -8},
               {2, -8},
               {2, -8}
             ]

      assert review.discrepancies == []
    end

    test "headbump resolves three tied players by seat order" do
      entries = [
        %{player_key: "top", points: 40000},
        %{player_key: "w", points: 20000, seat: :west, placement: 4, uma: -15},
        %{player_key: "e", points: 20000, seat: :east, placement: 2, uma: 5},
        %{player_key: "s", points: 20000, seat: :south, placement: 3, uma: -5}
      ]

      review = Scoring.review(@mjs, 4, 1, entries)

      assert review.results
             |> Enum.map(&{&1.player_key, &1.placement, &1.uma})
             |> Enum.sort() ==
               Enum.sort([
                 {"top", 1, 15},
                 {"e", 2, 5},
                 {"s", 3, -5},
                 {"w", 4, -15}
               ])

      assert review.discrepancies == []
    end

    test "results are invariant to the order tied entries arrive in" do
      game = [
        %{player_key: "a", points: 14000, seat: :east},
        %{player_key: "b", points: 14000, seat: :south},
        %{player_key: "c", points: 14000, seat: :west},
        %{player_key: "d", points: 40000, seat: :north}
      ]

      keyed = fn entries ->
        review = Scoring.review(@qcr_2026, 4, 2, entries)

        Map.new(review.results, fn r ->
          {r.player_key, {r.placement, r.uma, r.final_tenths}}
        end)
      end

      assert keyed.(game) == keyed.(Enum.reverse(game))
      assert keyed.(game) == keyed.(game |> Enum.drop(1) |> Enum.concat(Enum.take(game, 1)))
    end
  end

  describe "fractional pooling (defensive; no shipped table hits this)" do
    @broken_split struct!(Ruleset,
                    version: :synthetic,
                    name: "Synthetic",
                    base_ruleset: nil,
                    starting_score_3p: 35000,
                    target_score_3p: 35000,
                    uma_3p: [16, 0, -16],
                    starting_score_4p: 25000,
                    target_score_4p: 30000,
                    uma_4p: [12, 5, -3, -14],
                    leftovers: :lost,
                    tiebreaker: :split_uma,
                    variations: %{}
                  )

    test "non-integral pooled span flags :fractional_uma and keeps the exact value" do
      entries = [
        %{player_key: "p1", points: 40000},
        %{player_key: "p2", points: 40000},
        %{player_key: "p3", points: 20000},
        %{player_key: "p4", points: 10000}
      ]

      review = Scoring.review(@broken_split, 4, 1, entries)

      assert {:fractional_uma, ["p1", "p2"], pooled} =
               List.keyfind(review.discrepancies, :fractional_uma, 0)

      assert_in_delta pooled, 8.5, 0.001
      assert result_for(review, "p1").uma == 8.5
      # final chains off the exact expectation: (40000-25000)/100 + 8.5*10 = 235
      assert result_for(review, "p1").final_tenths == 235
    end

    test "thirds are detected too" do
      thirds = struct!(@broken_split, uma_4p: [8, 3, -3, -8])

      entries = [
        %{player_key: "solo", points: 60000},
        %{player_key: "t1", points: 20000},
        %{player_key: "t2", points: 20000},
        %{player_key: "t3", points: 20000}
      ]

      review = Scoring.review(thirds, 4, 1, entries)

      assert [{:fractional_uma, ["t1", "t2", "t3"], pooled}] = review.discrepancies
      assert_in_delta pooled, -8 / 3, 0.001
    end

    test "uma comparison is exact (no rounding fuzz on integral expectations)" do
      entries = [
        %{player_key: "z", points: 30000},
        %{player_key: "x", points: 25400, placement: 2, uma: 5},
        %{player_key: "y", points: 24600}
      ]

      review = Scoring.review(@qcr_2026, 4, 1, entries)

      assert {:uma, "x", 5, 4} in review.discrepancies
    end
  end
end
