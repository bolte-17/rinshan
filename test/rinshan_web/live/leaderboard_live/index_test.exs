defmodule RinshanWeb.LeaderboardLive.IndexTest do
  use RinshanWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import RinshanWeb.CoreComponents, only: [display_skill: 1, display_skill_delta: 1]

  alias Rinshan.Records
  alias Rinshan.Records.Ratings
  alias Rinshan.RecordsFixtures

  defp score(tag, rank, seat, points) do
    %{
      seat: seat,
      points: points,
      penalty: 0,
      rank: rank,
      uma: 0,
      plus_minus_tenths: 0,
      player: %{discord_id: tag}
    }
  end

  defp record_game(leaderboard, played_at) do
    {:ok, game} =
      Records.record_game(leaderboard, %{
        played_at: played_at,
        rounds: 2,
        scores: [
          score("alpha", 1, :east, 40_000),
          score("beta", 2, :south, 30_000),
          score("gamma", 3, :west, 22_000),
          score("delta", 4, :north, 18_000)
        ]
      })

    game
  end

  test "renders current skill in rankings and per-game changes on cards", %{conn: conn} do
    leaderboard = RecordsFixtures.leaderboard_fixture(%{name: "Club 2026", year: 2026})
    record_game(leaderboard, ~U[2026-04-01 19:00:00Z])
    second = record_game(leaderboard, ~U[2026-04-08 19:00:00Z])

    alpha = second.scores |> Enum.find(&(&1.player.discord_id == "alpha"))
    rating = {alpha.skill_mu, alpha.skill_sigma}
    {:ok, view, html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")

    assert html =~ "Rating"
    assert has_element?(view, "#leaderboard-#{leaderboard.id}-4")

    # rankings table shows alpha's latest rating, game cards show rating + delta
    assert html =~ display_skill(rating)

    assert %{delta: delta} = Map.fetch!(Ratings.game_rating_deltas(second), alpha.player_id)

    assert delta > 0
    assert has_element?(view, ".text-success", display_skill_delta(delta))
  end

  test "players without rated games show the unrated placeholder", %{conn: conn} do
    leaderboard = RecordsFixtures.leaderboard_fixture(%{name: "Friendly 2026", year: 2026})

    {:ok, _game} =
      Records.record_game(
        leaderboard,
        %{
          played_at: ~U[2026-04-01 19:00:00Z],
          rounds: 1,
          scores: [
            score("solo", 1, :east, 40_000),
            score("mate", 2, :south, 30_000),
            score("pal", 3, :west, 20_000)
          ]
        },
        skip_ratings: true
      )

    {:ok, _view, html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")

    # sanma board pending its refresh: ratings render as "–", no crash
    assert html =~ "–"
  end
end
