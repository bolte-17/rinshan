defmodule Rinshan.Records.PlayerProfileTest do
  use Rinshan.DataCase, async: true

  import Rinshan.RecordsFixtures

  alias Rinshan.Records

  defp unique_player(name, attrs \\ []) do
    n = System.unique_integer([:positive])

    player_fixture(
      Enum.into(attrs, %{
        name: name,
        discord_id: "ctx-#{n}-handle",
        discord_uid: 5_000_000 + n
      })
    )
  end

  defp play(leaderboard, played_at, specs, opts \\ []) do
    seats = [:east, :south, :west, :north]
    rounds = Keyword.get(opts, :rounds, 2)

    scores =
      specs
      |> Enum.with_index()
      |> Enum.map(fn {{player, rank, points, tenths}, idx} ->
        %{
          seat: Enum.at(seats, idx),
          rank: rank,
          points: points,
          penalty: 0,
          uma: 0,
          plus_minus_tenths: tenths,
          player: %{discord_id: player.discord_id}
        }
      end)

    {:ok, game} =
      Records.record_game(
        leaderboard,
        %{played_at: played_at, rounds: rounds, scores: scores},
        Keyword.drop(opts, [:rounds])
      )

    game
  end

  describe "get_player_table_stats/2" do
    test "aggregates per table size without mixing yonma and sanma" do
      lb = leaderboard_fixture(%{name: "Stats Board", year: 2026, type: :club})
      p = unique_player("Target")
      o1 = unique_player("O1")
      o2 = unique_player("O2")
      o3 = unique_player("O3")

      play(lb, ~U[2026-04-01 12:00:00Z], [
        {p, 1, 42_000, 200},
        {o1, 2, 30_000, 0},
        {o2, 3, 20_000, -50},
        {o3, 4, 10_000, -150}
      ])

      play(lb, ~U[2026-04-02 12:00:00Z], [
        {o1, 1, 40_000, 0},
        {o2, 2, 28_000, 0},
        {p, 3, 19_000, -80},
        {o3, 4, 13_000, 0}
      ])

      # east-only (1 round = 0.5 hanchan)
      play(
        lb,
        ~U[2026-04-03 12:00:00Z],
        [{p, 1, 38_000, 50}, {o1, 2, 30_000, 0}, {o2, 3, 22_000, 0}],
        rounds: 1
      )

      s4 = Records.get_player_table_stats(p.id, 4)

      assert s4.games == 2
      assert_in_delta s4.hanchan, 2.0, 0.001
      assert_in_delta s4.avg_score, 6.0, 0.001
      assert s4.placements == %{1 => 1, 2 => 0, 3 => 1, 4 => 0}

      s3 = Records.get_player_table_stats(p.id, 3)
      assert s3.games == 1
      assert_in_delta s3.hanchan, 0.5, 0.001
      assert_in_delta s3.avg_score, 10.0, 0.001
      assert s3.placements == %{1 => 1, 2 => 0, 3 => 0, 4 => 0}
    end

    test "returns nil avg_score and zero placements for a table size with no games" do
      p = unique_player("Empty")
      s = Records.get_player_table_stats(p.id, 4)

      assert s == %{
               games: 0,
               hanchan: 0.0,
               avg_score: nil,
               placements: %{1 => 0, 2 => 0, 3 => 0, 4 => 0}
             }
    end
  end

  describe "get_player_leaderboard_snapshot/1" do
    test "picks newest year, club before friendly, and ranks the player per table size" do
      sfx = System.unique_integer([:positive])
      club_name = "Snap Club 2025 #{sfx}"
      club = leaderboard_fixture(%{name: club_name, year: 2025, type: :club})

      friendly =
        leaderboard_fixture(%{name: "Snap Friendly 2025 #{sfx}", year: 2025, type: :friendly})

      old_club = leaderboard_fixture(%{name: "Snap Club 2024 #{sfx}", year: 2024, type: :club})

      p = unique_player("SnapTarget")
      rival = unique_player("SnapRival")
      o2 = unique_player("SnapO2")
      o3 = unique_player("SnapO3")

      field = [
        {p, 1, 40_000, 300},
        {rival, 2, 30_000, 0},
        {o2, 3, 20_000, -100},
        {o3, 4, 10_000, -200}
      ]

      play(old_club, ~U[2024-05-01 12:00:00Z], field)

      # most recent game overall, but still the friendly board of the same year
      play(
        friendly,
        ~U[2025-06-01 12:00:00Z],
        Enum.map(field, fn {pl, r, pt, t} ->
          {pl, r, pt, if(pl == p, do: 9990, else: t)}
        end)
      )

      play(club, ~U[2025-01-10 12:00:00Z], [
        {rival, 1, 50_000, 400},
        {p, 2, 30_000, 100},
        {o2, 3, 20_000, -100},
        {o3, 4, 10_000, -400}
      ])

      play(club, ~U[2025-02-10 12:00:00Z], [
        {p, 1, 45_000, 300},
        {rival, 2, 30_000, 50},
        {o2, 3, 20_000, -350}
      ])

      snap = Records.get_player_leaderboard_snapshot(p.id)
      assert snap.leaderboard.id == club.id

      yonma = snap.boards[4]
      assert yonma.rank == 2
      assert_in_delta yonma.score, 10.0, 0.001
      assert_in_delta yonma.hanchan, 1.0, 0.001

      sanma = snap.boards[3]
      assert sanma.rank == 1
      assert_in_delta sanma.score, 30.0, 0.001
      assert_in_delta sanma.hanchan, 1.0, 0.001
    end

    test "returns nil when the player has no leaderboard games" do
      p = unique_player("SnapEmpty")
      assert Records.get_player_leaderboard_snapshot(p.id) == nil
    end
  end

  describe "list_player_games/2" do
    test "returns newest-first games involving the player with preloads and filters" do
      lb = leaderboard_fixture(%{name: "Games Board", year: 2026})
      p = unique_player("Player")
      other = unique_player("Other")
      o1 = unique_player("G1")
      o2 = unique_player("G2")
      o3 = unique_player("G3")

      g1 =
        play(lb, ~U[2026-04-01 12:00:00Z], [
          {p, 1, 40_000, 100},
          {o1, 2, 30_000, 0},
          {o2, 3, 20_000, 0},
          {o3, 4, 10_000, -100}
        ])

      # game p is not part of
      play(lb, ~U[2026-04-02 12:00:00Z], [
        {other, 1, 40_000, 100},
        {o1, 2, 30_000, 0},
        {o2, 3, 20_000, 0},
        {o3, 4, 10_000, -100}
      ])

      g3 =
        play(lb, ~U[2026-04-03 12:00:00Z], [
          {p, 1, 45_000, 150},
          {o1, 2, 30_000, 0},
          {o2, 3, 20_000, -150}
        ])

      g4 =
        play(lb, ~U[2026-04-04 12:00:00Z], [
          {p, 2, 25_000, -20},
          {o1, 1, 41_000, 100},
          {o2, 3, 22_000, 0},
          {o3, 4, 12_000, -80}
        ])

      all = Records.list_player_games(p.id)
      assert Enum.map(all, & &1.id) == [g4.id, g3.id, g1.id]
      assert Enum.all?(all, &Ecto.assoc_loaded?(&1.scores))
      assert Enum.all?(all, &Ecto.assoc_loaded?(&1.leaderboard))
      assert Enum.all?(all, fn game -> Enum.all?(game.scores, &Ecto.assoc_loaded?(&1.player)) end)

      assert Records.list_player_games(p.id, player_count: 3) |> Enum.map(& &1.id) == [g3.id]

      assert Records.list_player_games(p.id, player_count: 4) |> Enum.map(& &1.id) == [
               g4.id,
               g1.id
             ]

      assert Records.list_player_games(p.id, limit: 2) |> Enum.map(& &1.id) == [g4.id, g3.id]
    end
  end
end
