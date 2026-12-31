defmodule Rinshan.Records.Sheets.ImportHelpersTest do
  use ExUnit.Case, async: true

  alias Rinshan.Records.Sheets.ImportHelpers

  describe "registry_from_rows/1" do
    test "normalizes modern registry rows and trims values" do
      rows = [
        %{"discord_id" => "alex", "name" => "Alex", "paid_membership" => "no"},
        %{"discord_id" => " zoe ", "name" => "Zoe (Display)", "paid_membership" => "yes"}
      ]

      assert [
               %{discord_id: "alex", name: "Alex", paid_membership: false},
               %{discord_id: "zoe", name: "Zoe (Display)", paid_membership: true}
             ] = ImportHelpers.registry_from_rows(rows)
    end

    test "drops rows without a discord handle" do
      assert ImportHelpers.registry_from_rows([%{"name" => "Ghost"}]) == []
    end

    test "legacy rows normalize identically, ignoring Mahjong Soul columns" do
      rows = [
        %{
          "name" => "Alex",
          "discord_id" => "alex",
          "paid_membership" => "yes",
          "ms_nickname" => "ghostwriter",
          "ms_friend_code" => "123456",
          "ms_id" => "789"
        }
      ]

      assert [%{discord_id: "alex", name: "Alex", paid_membership: true}] =
               ImportHelpers.registry_from_rows(rows)
    end
  end

  describe "game_type/1" do
    test "maps the core vocabulary" do
      assert ImportHelpers.game_type("Yonma Hanchan") == {:ok, {4, 2}}
      assert ImportHelpers.game_type("Sanma Tonpuu") == {:ok, {3, 1}}
    end

    test "rejects any value that is not exactly format + round" do
      assert {:error, {:unknown_game_type, _}} = ImportHelpers.game_type("Yonma Tonpuu (late)")
      assert {:error, {:unknown_game_type, _}} = ImportHelpers.game_type("Yonma")
      assert {:error, {:unknown_game_type, _}} = ImportHelpers.game_type("Sanma Grand Final")
      assert {:error, :missing_game_type} = ImportHelpers.game_type(nil)
    end
  end
end
