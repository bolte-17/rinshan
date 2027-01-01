defmodule Rinshan.Records.RenamePlayerTest do
  use Rinshan.DataCase, async: true

  import Rinshan.RecordsFixtures, only: [player_fixture: 1]

  alias Rinshan.Records

  describe "rename_player/2" do
    setup do
      n = System.unique_integer([:positive])

      %{
        player:
          player_fixture(%{
            name: "Original",
            discord_id: "rename-#{n}",
            paid_through: ~D[2027-06-30]
          })
      }
    end

    test "trims and persists the new name", %{player: player} do
      assert {:ok, updated} = Records.rename_player(player, %{name: "  New Name  "})
      assert updated.name == "New Name"
      assert Records.get_player!(player.id).name == "New Name"
    end

    test "leaves identity and membership fields untouched", %{player: player} do
      assert {:ok, updated} = Records.rename_player(player, %{name: "Renamed"})

      assert updated.id == player.id
      assert updated.discord_id == player.discord_id
      assert updated.discord_uid == player.discord_uid
      assert updated.paid_through == player.paid_through
    end

    test "rejects blank and out-of-bounds names", %{player: player} do
      for bad <- ["", "   ", "x", String.duplicate("y", 49)] do
        assert {:error, changeset} = Records.rename_player(player, %{name: bad})
        assert changeset.errors != []
      end

      assert Records.get_player!(player.id).name == "Original"
    end

    test "accepts the boundary lengths", %{player: player} do
      assert {:ok, _} = Records.rename_player(player, %{name: "ab"})
      assert {:ok, _} = Records.rename_player(player, %{name: String.duplicate("z", 48)})
    end
  end
end
