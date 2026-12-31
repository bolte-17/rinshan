defmodule Rinshan.Records.SheetsTest do
  use ExUnit.Case, async: true

  alias Rinshan.Records.Sheets

  describe "column_keys/1" do
    test "snake-cases unique headers unchanged" do
      assert Sheets.column_keys(["Timestamp", "Game Mode", "Leftover Points"]) ==
               ["timestamp", "game_mode", "leftover_points"]
    end

    test "suffixes repeated headers positionally" do
      # the legacy Raw Scores shape: four "Score" columns
      assert Sheets.column_keys(["Timestamp", "Score", "Score", "Score", "Score"]) ==
               ["timestamp", "score", "score_2", "score_3", "score_4"]
    end

    test "suffixed candidates never collide with literal names" do
      # second "Score" claims the score_2 slot; the literal "score_2" header
      # that arrives later gets renumbered rather than duplicating a key
      assert Sheets.column_keys(["Score", "Score", "score_2"]) == [
               "score",
               "score_2",
               "score_2_2"
             ]
    end

    test "blank and nil headers receive suffixes instead of colliding" do
      assert Sheets.column_keys(["Name", nil, "", "Name"]) == ["name", "", "_2", "name_2"]
    end
  end
end
