defmodule Rinshan.Records.Sheets.PerGameTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Rinshan.Records.Leaderboard
  alias Rinshan.Records.Sheets.PerGame

  @club_2025 %Leaderboard{
    name: "Club 2025",
    sheets_id: "test-id",
    ruleset: :qcr_2025,
    type: :club,
    year: 2025
  }

  # Mirrors the verified 2025-04-27 20:10:49 yonma hanchan row:
  # uma table [8, 3, -3, -8] doubled -> finals 42.1 / 1.1 / -14.7 / -28.5
  @raw_row %{
    "timestamp" => "2025-04-27 20:10:49",
    "game_mode" => "Yonma Hanchan",
    "irl" => "yes",
    "1st_place" => "alex",
    "score" => "51100",
    "2nd_place" => "bob",
    "score_2" => "20100",
    "3rd_place" => "cara",
    "score_3" => "16300",
    "4th_place" => "dan",
    "score_4" => "12500",
    "leftover_points" => "0",
    "1st_chombo" => "0",
    "2nd_chombo" => "0",
    "3rd_chombo" => "0",
    "4th_chombo" => "0"
  }

  describe "games_from_rows/2" do
    test "builds record_game attrs from a wide row" do
      [attrs] = PerGame.games_from_rows([@raw_row], @club_2025)

      assert attrs["player_count"] == 4
      assert attrs["rounds"] == 2
      # 20:10 EDT = 00:10 UTC next day
      assert %DateTime{year: 2025, month: 4, day: 28, hour: 0, minute: 10, time_zone: "Etc/UTC"} =
               attrs["played_at"]

      first = Enum.find(attrs["scores"], &(&1["rank"] == 1))
      assert first["points"] == 51100
      assert first["uma"] == 16
      assert first["penalty"] == 0
      assert first["plus_minus_tenths"] == 421
      assert first["player"]["discord_id"] == "alex"
      refute Map.has_key?(first, "seat")

      fourth = Enum.find(attrs["scores"], &(&1["rank"] == 4))
      assert fourth["uma"] == -16
      assert fourth["plus_minus_tenths"] == -285
    end

    test "chomobo counts become -10 penalties and net into finals" do
      row = put_in(@raw_row["4th_chombo"], "1")
      [attrs] = PerGame.games_from_rows([row], @club_2025)

      fourth = Enum.find(attrs["scores"], &(&1["rank"] == 4))
      assert fourth["penalty"] == -10
      # -12.5 (raw diff / 1000) - 16 (uma) - 10 (chombo) = -38.5
      assert fourth["plus_minus_tenths"] == -385
    end

    test "sanma rows omit the 4th slot" do
      row =
        @raw_row
        |> Map.take([
          "timestamp",
          "game_mode",
          "1st_place",
          "score",
          "2nd_place",
          "score_2",
          "3rd_place",
          "score_3",
          "4th_place",
          "leftover_points"
        ])
        |> Map.merge(%{
          "game_mode" => "Sanma Hanchan",
          "4th_place" => "",
          "timestamp" => "2025-05-11 19:53:07"
        })

      [attrs] = PerGame.games_from_rows([row], @club_2025)
      assert attrs["player_count"] == 3
      assert length(attrs["scores"]) == 3

      # qcr_2025 sanma [8, 0, -8] doubled
      assert Enum.map(attrs["scores"], & &1["uma"]) == [16, 0, -16]
    end

    test "tonpuu games take the undoubled table" do
      row = Map.put(@raw_row, "game_mode", "Yonma Tonpuu")
      [attrs] = PerGame.games_from_rows([row], @club_2025)

      assert Enum.map(attrs["scores"], & &1["plus_minus_tenths"]) == [341, -19, -117, -205]
    end

    test "skips rows whose filled slots disagree with the game mode" do
      row = Map.put(@raw_row, "game_mode", "Sanma Hanchan")

      log =
        capture_log(fn ->
          assert PerGame.games_from_rows([row], @club_2025) == []
        end)

      assert log =~ "slot_count_mismatch"
    end

    test "skips rows with unparseable points" do
      row = Map.put(@raw_row, "score", "tenpai...")

      log =
        capture_log(fn ->
          assert PerGame.games_from_rows([row], @club_2025) == []
        end)

      assert log =~ "missing_points"
    end

    test "warns when placement column order contradicts points, still imports" do
      # 2nd place outscored 1st: suspicious, but scores stay source of truth
      row = @raw_row |> Map.put("score", "20100") |> Map.put("score_2", "51100")

      log = capture_log(fn -> assert [_attrs] = PerGame.games_from_rows([row], @club_2025) end)

      assert log =~ "scored below"
    end

    test "ties (equal points across adjacent slots) do not warn" do
      row = @raw_row |> Map.put("score_2", "51100")

      log = capture_log(fn -> PerGame.games_from_rows([row], @club_2025) end)

      refute log =~ "scored below"
    end

    test "skips rows with an unparseable chombo count" do
      row = Map.put(@raw_row, "3rd_chombo", "seems like one?")

      log =
        capture_log(fn ->
          assert PerGame.games_from_rows([row], @club_2025) == []
        end)

      assert log =~ "unparseable_chombo"
    end

    test "absent or blank chombo cells are legitimately zero" do
      row = @raw_row |> Map.put("3rd_chombo", "") |> Map.delete("4th_chombo")
      [attrs] = PerGame.games_from_rows([row], @club_2025)

      third = Enum.find(attrs["scores"], &(&1["rank"] == 3))
      fourth = Enum.find(attrs["scores"], &(&1["rank"] == 4))
      assert third["penalty"] == 0
      assert fourth["penalty"] == 0
    end
  end
end
