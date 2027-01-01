defmodule Rinshan.Records.LeaderboardTest do
  use Rinshan.DataCase, async: true

  alias Rinshan.Records.Leaderboard

  describe "effective_end_date/1" do
    test "returns the explicit end_date when set" do
      assert Leaderboard.effective_end_date(%Leaderboard{
               end_date: ~D[2027-12-19],
               year: 2027
             }) == ~D[2027-12-19]
    end

    test "defaults to Dec 31 of the year when end_date is nil" do
      assert Leaderboard.effective_end_date(%Leaderboard{end_date: nil, year: 2026}) ==
               ~D[2026-12-31]
    end

    test "returns nil when neither end_date nor year is set" do
      assert Leaderboard.effective_end_date(%Leaderboard{end_date: nil, year: nil}) == nil
    end
  end
end
