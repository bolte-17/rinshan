defmodule RinshanWeb.ErrorHelpersTest do
  use ExUnit.Case, async: true

  alias Rinshan.Records.{Game, Score}
  alias RinshanWeb.ErrorHelpers

  describe "changeset_errors/1" do
    test "formats nested association errors and enum values without crashing on type opts" do
      game_changeset =
        Game.changeset(%Game{}, %{
          "played_at" => "2026-05-01T18:00:00Z",
          "rounds" => 8,
          "player_count" => 4,
          "leftover_points" => 0,
          "scores" => [
            %{
              "seat" => "bad",
              "points" => nil,
              "penalty" => 0,
              "plus_minus_tenths" => 0
            },
            %{
              "seat" => "east",
              "points" => 25_000,
              "penalty" => 0,
              "plus_minus_tenths" => 0
            }
          ]
        })

      errors = ErrorHelpers.changeset_errors(game_changeset)

      assert errors.rounds == ["must be 1 (East-only) or 2 (East-South)"]

      assert errors.scores == [
               %{
                 seat: ["must be one of: east, north, south, west"],
                 points: ["can't be blank"]
               },
               %{}
             ]
    end

    test "formats plain changeset errors" do
      changeset =
        Score.changeset(%Score{}, %{points: nil, penalty: 0, plus_minus_tenths: 0})

      assert ErrorHelpers.changeset_errors(changeset) == %{points: ["can't be blank"]}
    end
  end

  describe "format_error/1" do
    test "interpolates only placeholders present in the message" do
      opts = [
        validation: :length,
        kind: :max,
        count: 10,
        type: {:parameterized, {Ecto.Enum, %{}}}
      ]

      assert ErrorHelpers.format_error({"should be at most %{count} character(s)", opts}) ==
               "should be at most 10 character(s)"
    end

    test "leaves custom messages unchanged even when non-string enum opts are present" do
      opts = [validation: :inclusion, enum: [1, 2]]

      assert ErrorHelpers.format_error({"must be 1 (East-only) or 2 (East-South)", opts}) ==
               "must be 1 (East-only) or 2 (East-South)"
    end

    test "keeps generic invalid message when enum opt is not a list of strings" do
      assert ErrorHelpers.format_error({"is invalid", [validation: :inclusion, enum: [1, 2]]}) ==
               "is invalid"

      assert ErrorHelpers.format_error({"is invalid", [type: :integer]}) == "is invalid"
    end
  end
end
