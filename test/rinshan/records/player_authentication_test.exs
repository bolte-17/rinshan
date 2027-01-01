defmodule Rinshan.Records.PlayerAuthenticationTest do
  use Rinshan.DataCase, async: true

  alias Rinshan.Records
  alias Rinshan.RecordsFixtures

  describe "authenticate_player/2" do
    test "prefers the discord_uid snowflake" do
      player =
        RecordsFixtures.player_fixture(%{discord_uid: 111, discord_id: "old-handle"})

      # username ignored entirely once the uid matches
      assert {:ok, authed} = Records.authenticate_player(111, "someone-else")
      assert authed.id == player.id
    end

    test "falls back to the handle and backfills the uid" do
      player = RecordsFixtures.player_fixture(%{discord_uid: nil, discord_id: "alice"})

      assert {:ok, authed} = Records.authenticate_player(222, "Alice ")
      assert authed.id == player.id
      assert authed.discord_uid == 222
      assert Records.get_player!(player.id).discord_uid == 222
    end

    test "never claims a handle on a row that already has a uid" do
      _uid_pinned =
        RecordsFixtures.player_fixture(%{discord_uid: 333, discord_id: "alice"})

      assert {:error, :not_found} = Records.authenticate_player(444, "alice")
    end

    test "no match leaves no trace" do
      RecordsFixtures.player_fixture(%{discord_uid: nil, discord_id: "someone-else"})

      assert {:error, :not_found} = Records.authenticate_player(555, "nobody")
    end
  end
end
