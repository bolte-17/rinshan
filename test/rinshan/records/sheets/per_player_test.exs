defmodule Rinshan.Records.Sheets.PerPlayerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Rinshan.Records.Leaderboard
  alias Rinshan.Records.Sheets.PerPlayer

  # A Club-2026-shaped "Yonma Tonpuu" game (2026-01-18 15:05:33 local),
  # rows as returned by GSS fetch_sheet/2.
  @game_row %{
    "timestamp" => "2026-01-18 15:05:33",
    "game_type" => "Yonma Tonpuu",
    "leftover_points" => "0"
  }

  @score_rows [
    %{
      "timestamp" => "2026-01-18 15:05:33",
      "game_type" => "Yonma Tonpuu",
      "seat" => "East",
      "discord_id" => "mia",
      "raw_score" => "25400",
      "placement" => "2",
      "uma" => "4",
      "penalty" => "0",
      "final_score" => "4.4"
    },
    %{
      "timestamp" => "2026-01-18 15:05:33",
      "game_type" => "Yonma Tonpuu",
      "seat" => "South",
      "discord_id" => "noah",
      "raw_score" => "24200",
      "placement" => "3",
      "uma" => "-4",
      "penalty" => "0",
      "final_score" => "-4.8"
    },
    %{
      "timestamp" => "2026-01-18 15:05:33",
      "game_type" => "Yonma Tonpuu",
      "seat" => "West",
      "discord_id" => "olivia",
      "raw_score" => "15800",
      "placement" => "4",
      "uma" => "-12",
      "penalty" => "0",
      "final_score" => "-21.2"
    },
    %{
      "timestamp" => "2026-01-18 15:05:33",
      "game_type" => "Yonma Tonpuu",
      "seat" => "North",
      "discord_id" => "liam",
      "raw_score" => "34600",
      "placement" => "1",
      "uma" => "12",
      "penalty" => "0",
      "final_score" => "21.6"
    }
  ]

  @club_2026 %Leaderboard{
    name: "Club 2026",
    sheets_id: "test-id",
    ruleset: :qcr_2026,
    type: :club,
    year: 2026
  }

  describe "registry_from_rows/1" do
    test "normalizes registry rows" do
      rows = [
        %{"discord_id" => "alex", "name" => "Joel", "paid_membership" => "no"},
        %{"discord_id" => "zoe", "name" => " Zoe (Display) ", "paid_membership" => "yes"}
      ]

      assert [
               %{discord_id: "alex", name: "Joel", paid_membership: false},
               %{discord_id: "zoe", name: "Zoe (Display)", paid_membership: true}
             ] = PerPlayer.registry_from_rows(rows)
    end

    test "drops rows without a discord handle" do
      assert PerPlayer.registry_from_rows([%{"name" => "Ghost"}]) == []
    end
  end

  describe "games_from_rows/3" do
    test "builds record_game attrs from games and scores tabs" do
      [attrs] = PerPlayer.games_from_rows([@game_row], @score_rows, @club_2026)

      assert attrs["player_count"] == 4
      assert attrs["rounds"] == 1
      assert attrs["leftover_points"] == 0
      # 15:05 EST = 20:05 UTC
      assert %DateTime{hour: 20, minute: 5, second: 33, time_zone: "Etc/UTC"} = attrs["played_at"]

      assert [east, _south, _west, north] = Enum.map(attrs["scores"], & &1["seat"])
      assert east == "east"
      assert north == "north"

      mia = Enum.find(attrs["scores"], &(&1["player"]["discord_id"] == "mia"))
      assert mia["points"] == 25400
      assert mia["rank"] == 2
      assert mia["uma"] == 4
      assert mia["penalty"] == 0
      assert mia["plus_minus_tenths"] == 44
    end

    test "skips rows whose timestamp is not a string-like value" do
      weird = %{@game_row | "timestamp" => ~D[2026-01-18]}

      log =
        capture_log(fn ->
          assert PerPlayer.games_from_rows([weird], [], @club_2026) == []
        end)

      assert log =~ "bad_timestamp"
    end

    test "skips games missing score rows and warns about orphans" do
      orphan = List.update_at(@score_rows, 0, &Map.put(&1, "timestamp", "2099-01-01 00:00:00"))

      log =
        capture_log(fn ->
          assert PerPlayer.games_from_rows([@game_row], orphan, @club_2026) == []
        end)

      assert log =~ "score_count_mismatch"
      assert log =~ "no Games row"
    end

    test "skips blank registry-era tabs without crashing" do
      assert PerPlayer.games_from_rows([], [], @club_2026) == []
    end

    test "falls back to ruleset math when final score is missing" do
      score_rows =
        Enum.map(@score_rows, fn row ->
          if row["discord_id"] == "mia" do
            Map.put(row, "final_score", nil)
          else
            row
          end
        end)

      [attrs] = PerPlayer.games_from_rows([@game_row], score_rows, @club_2026)

      mia = Enum.find(attrs["scores"], &(&1["player"]["discord_id"] == "mia"))
      assert mia["plus_minus_tenths"] == 44
    end

    test "warns but keeps sheet values when final score disagrees with computation" do
      bad = List.update_at(@score_rows, 0, &Map.put(&1, "final_score", "99.9"))

      log =
        capture_log(fn ->
          [attrs] = PerPlayer.games_from_rows([@game_row], bad, @club_2026)

          mia = Enum.find(attrs["scores"], &(&1["player"]["discord_id"] == "mia"))
          assert mia["plus_minus_tenths"] == 999
        end)

      assert log =~ "does not match computed value"
    end

    test "warns when uma disagrees with the ruleset table" do
      bad = List.update_at(@score_rows, 3, &Map.put(&1, "uma", "30"))

      log = capture_log(fn -> PerPlayer.games_from_rows([@game_row], bad, @club_2026) end)
      assert log =~ "uma 30 for placement 1 does not match ruleset value 12"
    end

    test "scales expected uma by rounds for hanchan games" do
      game_row = %{
        @game_row
        | "game_type" => "Yonma Hanchan",
          "timestamp" => "2026-02-01 12:00:00"
      }

      # tonpuu uma [12, 4, -4, -12] doubled for hanchan, final = raw diff / 1000 + uma
      hanchan_scores = [
        %{
          "discord_id" => "a",
          "seat" => "East",
          "raw_score" => "25400",
          "placement" => "2",
          "uma" => "8",
          "penalty" => "0",
          "final_score" => "8.4"
        },
        %{
          "discord_id" => "b",
          "seat" => "South",
          "raw_score" => "24200",
          "placement" => "3",
          "uma" => "-8",
          "penalty" => "0",
          "final_score" => "-8.8"
        },
        %{
          "discord_id" => "c",
          "seat" => "West",
          "raw_score" => "15800",
          "placement" => "4",
          "uma" => "-24",
          "penalty" => "0",
          "final_score" => "-33.2"
        },
        %{
          "discord_id" => "d",
          "seat" => "North",
          "raw_score" => "34600",
          "placement" => "1",
          "uma" => "24",
          "penalty" => "0",
          "final_score" => "33.6"
        }
      ]

      hanchan_scores =
        Enum.map(hanchan_scores, fn row ->
          Map.merge(row, %{
            "timestamp" => "2026-02-01 12:00:00",
            "game_type" => "Yonma Hanchan"
          })
        end)

      log =
        capture_log(fn -> PerPlayer.games_from_rows([game_row], hanchan_scores, @club_2026) end)

      assert log == ""
    end

    test "rejects rows with unknown game types" do
      weird = %{@game_row | "game_type" => "Sanma Grand Final"}
      scores = Enum.map(@score_rows, &Map.put(&1, "game_type", "Sanma Grand Final"))

      log =
        capture_log(fn ->
          assert PerPlayer.games_from_rows([weird], scores, @club_2026) == []
        end)

      assert log =~ "unknown_game_type"
    end

    test "penalty rows: sheet final is trusted and penalty math checks out" do
      # real chombo row: (45300 - 35000)/1000 + 0 + -10 = 0.3
      game_row = %{
        "timestamp" => "2026-03-29 21:05:14",
        "game_type" => "Sanma Hanchan",
        "leftover_points" => "0"
      }

      scores = [
        %{
          "timestamp" => "2026-03-29 21:05:14",
          "game_type" => "Sanma Hanchan",
          "seat" => "South",
          "discord_id" => "sophia",
          "raw_score" => "45300",
          "placement" => "2",
          "uma" => "0",
          "penalty" => "-10",
          "final_score" => "0.3"
        },
        %{
          "timestamp" => "2026-03-29 21:05:14",
          "game_type" => "Sanma Hanchan",
          "seat" => "East",
          "discord_id" => "winner",
          "raw_score" => "60000",
          "placement" => "1",
          "uma" => "24",
          "penalty" => "0",
          "final_score" => "49.0"
        },
        %{
          "timestamp" => "2026-03-29 21:05:14",
          "game_type" => "Sanma Hanchan",
          "seat" => "West",
          "discord_id" => "loser",
          "raw_score" => "-300",
          "placement" => "3",
          "uma" => "-24",
          "penalty" => "0",
          "final_score" => "-59.3"
        }
      ]

      log =
        capture_log(fn ->
          [attrs] = PerPlayer.games_from_rows([game_row], scores, @club_2026)
          ben = Enum.find(attrs["scores"], &(&1["player"]["discord_id"] == "sophia"))
          assert ben["penalty"] == -10
          assert ben["uma"] == 0
          assert ben["plus_minus_tenths"] == 3
        end)

      assert log == ""
    end

    test "missing final score falls back to computation including penalty" do
      game_row = %{@game_row | "timestamp" => "2026-01-18 15:05:33"}

      no_final =
        List.update_at(@score_rows, 0, fn row ->
          row |> Map.put("final_score", "") |> Map.put("penalty", "-10")
        end)

      log =
        capture_log(fn ->
          [attrs] = PerPlayer.games_from_rows([game_row], no_final, @club_2026)

          mia =
            Enum.find(attrs["scores"], &(&1["player"]["discord_id"] == "mia"))

          # (25400 - 25000)/100 + (4 - 10) * 10 = 4 - 60 = -56 tenths
          assert mia["penalty"] == -10
          assert mia["plus_minus_tenths"] == -56
        end)

      assert log == ""
    end

    test "unrecorded chombo (penalty blank, final already docked) is flagged" do
      # the 2026-04-12 shape: ethan's final -21 implies pen=-10, but pen was recorded as 0
      game_row = %{
        "timestamp" => "2026-04-12 15:04:40",
        "game_type" => "Yonma Hanchan",
        "leftover_points" => "0"
      }

      scores = [
        %{
          "timestamp" => "2026-04-12 15:04:40",
          "game_type" => "Yonma Hanchan",
          "seat" => "East",
          "discord_id" => "jackson",
          "raw_score" => "6500",
          "placement" => "4",
          "uma" => "-24",
          "penalty" => "0",
          "final_score" => "-42.5"
        },
        %{
          "timestamp" => "2026-04-12 15:04:40",
          "game_type" => "Yonma Hanchan",
          "seat" => "South",
          "discord_id" => "noah",
          "raw_score" => "22200",
          "placement" => "2",
          "uma" => "8",
          "penalty" => "0",
          "final_score" => "5.2"
        },
        %{
          "timestamp" => "2026-04-12 15:04:40",
          "game_type" => "Yonma Hanchan",
          "seat" => "West",
          "discord_id" => "ethan",
          "raw_score" => "22000",
          "placement" => "3",
          "uma" => "-8",
          "penalty" => "0",
          "final_score" => "-21"
        },
        %{
          "timestamp" => "2026-04-12 15:04:40",
          "game_type" => "Yonma Hanchan",
          "seat" => "North",
          "discord_id" => "kate",
          "raw_score" => "49300",
          "placement" => "1",
          "uma" => "24",
          "penalty" => "0",
          "final_score" => "48.3"
        }
      ]

      log =
        capture_log(fn ->
          [attrs] = PerPlayer.games_from_rows([game_row], scores, @club_2026)

          ethan_row = Enum.find(attrs["scores"], &(&1["player"]["discord_id"] == "ethan"))
          # sheet value stays authoritative despite the mismatch
          assert ethan_row["plus_minus_tenths"] == -210
          assert ethan_row["penalty"] == 0
        end)

      assert log =~ "final score for ethan of -21.0 does not match computed value -11.0"
    end

    test "maps sanma game types to three players" do
      game_row = %{@game_row | "game_type" => "Sanma Hanchan"}

      sanma_scores =
        @score_rows
        |> Enum.take(3)
        |> Enum.map(&Map.put(&1, "game_type", "Sanma Hanchan"))

      # yonma-flavored uma fixtures will warn; only the mapping itself matters here
      capture_log(fn ->
        [attrs] = PerPlayer.games_from_rows([game_row], sanma_scores, @club_2026)
        assert attrs["player_count"] == 3
        assert attrs["rounds"] == 2
      end)
    end

    test "split_uma ties produce no warnings (hanchan 3rd/4th tie)" do
      game_row = %{
        "timestamp" => "2026-10-11 17:14:22",
        "game_type" => "Yonma Hanchan",
        "leftover_points" => "0"
      }

      scores = [
        %{
          "discord_id" => "emma",
          "seat" => "East",
          "raw_score" => "14000",
          "placement" => "3",
          "uma" => "-16",
          "penalty" => "0",
          "final_score" => "-27"
        },
        %{
          "discord_id" => "lucas",
          "seat" => "South",
          "raw_score" => "34000",
          "placement" => "2",
          "uma" => "8",
          "penalty" => "0",
          "final_score" => "17"
        },
        %{
          "discord_id" => "mia",
          "seat" => "West",
          "raw_score" => "38000",
          "placement" => "1",
          "uma" => "24",
          "penalty" => "0",
          "final_score" => "37"
        },
        %{
          "discord_id" => "ava",
          "seat" => "North",
          "raw_score" => "14000",
          "placement" => "3",
          "uma" => "-16",
          "penalty" => "0",
          "final_score" => "-27"
        }
      ]

      scores =
        Enum.map(
          scores,
          &Map.merge(&1, %{
            "timestamp" => "2026-10-11 17:14:22",
            "game_type" => "Yonma Hanchan"
          })
        )

      log = capture_log(fn -> PerPlayer.games_from_rows([game_row], scores, @club_2026) end)

      assert log == ""
    end

    test "flags split_uma ties given distinct placements" do
      game_row = %{
        "timestamp" => "2026-10-11 17:14:22",
        "game_type" => "Yonma Hanchan",
        "leftover_points" => "0"
      }

      scores = [
        %{
          "discord_id" => "emma",
          "seat" => "East",
          "raw_score" => "14000",
          "placement" => "3",
          "uma" => "-16",
          "penalty" => "0",
          "final_score" => "-27"
        },
        %{
          "discord_id" => "lucas",
          "seat" => "South",
          "raw_score" => "34000",
          "placement" => "2",
          "uma" => "8",
          "penalty" => "0",
          "final_score" => "17"
        },
        %{
          "discord_id" => "mia",
          "seat" => "West",
          "raw_score" => "38000",
          "placement" => "1",
          "uma" => "24",
          "penalty" => "0",
          "final_score" => "37"
        },
        # tied on points with East but declared 4th, so una table slot -24 too
        %{
          "discord_id" => "ava",
          "seat" => "North",
          "raw_score" => "14000",
          "placement" => "4",
          "uma" => "-24",
          "penalty" => "0",
          "final_score" => "-35"
        }
      ]

      scores =
        Enum.map(
          scores,
          &Map.merge(&1, %{
            "timestamp" => "2026-10-11 17:14:22",
            "game_type" => "Yonma Hanchan"
          })
        )

      log = capture_log(fn -> PerPlayer.games_from_rows([game_row], scores, @club_2026) end)

      assert log =~ "placement 4 for ava does not match points order"
      assert log =~ "uma -24 for placement 4 does not match ruleset value -16"
    end
  end
end
