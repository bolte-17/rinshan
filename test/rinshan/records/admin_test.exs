defmodule Rinshan.Records.AdminTest do
  use Rinshan.DataCase, async: true

  import Rinshan.RecordsFixtures

  alias Rinshan.Records

  describe "admin?/1" do
    test "matches synthetic snowflakes from the configured club-admin list" do
      assert Records.admin?(player_fixture(%{discord_uid: 101, discord_id: "admin-a"}))
      assert Records.admin?(player_fixture(%{discord_uid: 102, discord_id: "admin-b"}))
    end

    test "ordinary players are not admins" do
      refute Records.admin?(player_fixture(%{discord_uid: 424_242, discord_id: "member"}))
    end

    test "a nil player or unbackfilled uid is never an admin" do
      refute Records.admin?(nil)
      refute Records.admin?(player_fixture(%{discord_uid: nil, discord_id: "no-uid"}))
    end
  end
end
