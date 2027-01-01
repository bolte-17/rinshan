defmodule RinshanWeb.PlayerLive.ShowTest do
  use RinshanWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Rinshan.RecordsFixtures
  import RinshanWeb.CoreComponents, only: [display_skill: 1]

  alias Rinshan.Records
  alias Rinshan.Records.Ratings
  alias Rinshan.Repo

  defp unique_player(name, attrs \\ []) do
    n = System.unique_integer([:positive])

    player_fixture(
      Enum.into(attrs, %{
        name: name,
        discord_id: "lv-#{n}-handle",
        discord_uid: 7_000_000 + n,
        paid_through: ~D[2027-06-30]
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

    Repo.preload(game, [:leaderboard, scores: [:player]])
  end

  defp yonma_specs(target, rank, points, tenths, pool) do
    others = pool |> Enum.reject(&(&1.id == target.id)) |> Enum.take(3)
    other_ranks = Enum.reject(1..4, &(&1 == rank))

    other_specs =
      Enum.zip(other_ranks, others)
      |> Enum.map(fn {r, p} -> {p, r, default_points(r, 4), 0} end)

    [{target, rank, points, tenths} | other_specs]
    |> Enum.sort_by(fn {_p, r, _pts, _t} -> r end)
  end

  defp sanma_specs(target, rank, points, tenths, pool) do
    others = pool |> Enum.reject(&(&1.id == target.id)) |> Enum.take(2)
    other_ranks = Enum.reject(1..3, &(&1 == rank))

    other_specs =
      Enum.zip(other_ranks, others)
      |> Enum.map(fn {r, p} -> {p, r, default_points(r, 3), 0} end)

    [{target, rank, points, tenths} | other_specs]
    |> Enum.sort_by(fn {_p, r, _pts, _t} -> r end)
  end

  defp default_points(rank, 4), do: %{1 => 40_000, 2 => 30_000, 3 => 20_000, 4 => 10_000}[rank]
  defp default_points(rank, 3), do: %{1 => 40_000, 2 => 30_000, 3 => 20_000}[rank]

  defp player_pool(p, prefix) do
    [p | Enum.map(1..3, fn i -> unique_player("#{prefix}-opp-#{i}") end)]
  end

  test "renders name, yonma/sanma stats, ratings, sparklines, and never leaks private fields", %{
    conn: conn
  } do
    lb = leaderboard_fixture(%{year: 2026, type: :club, ruleset: :qcr_2026})

    p =
      unique_player("Riverstone",
        discord_id: "ultra-secret-discord-handle",
        discord_uid: 998_877_665_544,
        paid_through: ~D[2033-07-19]
      )

    pool = player_pool(p, "stats")
    base = ~U[2026-04-01 12:00:00Z]

    y1 = play(lb, base, yonma_specs(p, 1, 42_000, 200, pool))
    play(lb, DateTime.add(base, 3600, :second), yonma_specs(p, 3, 19_000, -80, pool))
    g3 = play(lb, DateTime.add(base, 7200, :second), sanma_specs(p, 2, 32_000, -50, pool))

    {:ok, view, html} = live(conn, ~p"/players/#{p.id}")

    assert has_element?(view, "#player-name", "Riverstone")
    assert has_element?(view, "#table-size-4.btn-primary")

    # only one stat card is rendered at a time (yonma by default)
    assert has_element?(view, "#player-stats-4")
    refute has_element?(view, "#player-stats-3")
    assert has_element?(view, "#player-stats-4-games", "2")
    assert has_element?(view, "#player-stats-4-hanchan", "2")
    refute has_element?(view, "#player-stats-4-score")
    refute has_element?(view, "#player-stats-4-avg-rank")
    assert has_element?(view, "#player-stats-4-avg-score", "+6.00")
    assert has_element?(view, "#player-stats-4-place-1", "1")
    assert has_element?(view, "#player-stats-4-place-1-pct", "50%")
    assert has_element?(view, "#player-stats-4-place-2", "0")
    assert has_element?(view, "#player-stats-4-place-2-pct", "0%")
    assert has_element?(view, "#player-stats-4-place-3", "1")
    assert has_element?(view, "#player-stats-4-place-3-pct", "50%")
    assert has_element?(view, "#player-stats-4-place-4", "0")
    assert has_element?(view, "#player-stats-4-place-4-pct", "0%")
    refute has_element?(view, "#player-stats-4-place-bar-1")
    assert has_element?(view, "#player-stats-4-sparkline-year-label-2026", "2026")
    assert has_element?(view, "#player-stats-4-sparkline-year-tick-2026")

    rating4 = Map.fetch!(Ratings.current_ratings([p.id], 4), p.id)
    assert has_element?(view, "#player-stats-4-rating", display_skill(rating4))
    assert has_element?(view, "#player-stats-4-sparkline-line")
    refute has_element?(view, "#player-stats-4-net-delta")
    refute has_element?(view, "#player-stats-4-sparkline-empty")
    assert has_element?(view, "#placement-chart-point-#{y1.id}")

    # Privacy: only the player's name may appear, never handles/ids/membership dates
    refute html =~ "ultra-secret-discord-handle"
    refute html =~ "998877665544"
    refute html =~ "2033-07-19"
    refute html =~ "paid_through"

    # shared Yonma/Sanma control switches BOTH the top stat card and placement trend
    view |> element("#table-size-3") |> render_click()

    assert has_element?(view, "#table-size-3.btn-primary")
    assert has_element?(view, "#player-stats-3")
    refute has_element?(view, "#player-stats-4")
    assert has_element?(view, "#player-stats-3-games", "1")
    assert has_element?(view, "#player-stats-3-avg-score", "-5.00")
    refute has_element?(view, "#player-stats-3-score")
    assert has_element?(view, "#player-stats-3-place-1", "0")
    assert has_element?(view, "#player-stats-3-place-2", "1")
    assert has_element?(view, "#player-stats-3-place-2-pct", "100%")
    assert has_element?(view, "#player-stats-3-place-3", "0")
    refute has_element?(view, "#player-stats-3-place-4")

    rating3 = Map.fetch!(Ratings.current_ratings([p.id], 3), p.id)
    assert has_element?(view, "#player-stats-3-rating", display_skill(rating3))
    assert has_element?(view, "#player-stats-3-sparkline-line")
    refute has_element?(view, "#player-stats-3-net-delta")

    assert has_element?(view, "#placement-chart-point-#{g3.id}")
    refute has_element?(view, "#placement-chart-point-#{y1.id}")

    sanma_html = render(view)
    refute sanma_html =~ "ultra-secret-discord-handle"
    refute sanma_html =~ "998877665544"
    refute sanma_html =~ "2033-07-19"
  end

  test "unrated player with no games renders placeholders and empty states", %{conn: conn} do
    p = unique_player("FreshPlayer")
    {:ok, view, html} = live(conn, ~p"/players/#{p.id}")

    # nothing public to summarize yet -> no og:description, but the page still unfurls by title
    refute html =~ "og:description"
    assert html =~ "og:title"

    assert has_element?(view, "#player-stats-4-rating", "–")
    assert has_element?(view, "#player-stats-4-avg-score", "–")
    assert has_element?(view, "#player-stats-4-place-1", "0")
    assert has_element?(view, "#player-stats-4-place-1-pct", "–")
    assert has_element?(view, "#player-stats-4-place-4-pct", "–")
    refute has_element?(view, "#player-stats-4-place-bar-1")
    assert has_element?(view, "#player-stats-4-sparkline-empty")
    assert has_element?(view, "#placement-chart-empty")
    refute has_element?(view, "#player-leaderboards")
    assert has_element?(view, "#player-games-empty:only-child")

    view |> element("#table-size-3") |> render_click()
    assert has_element?(view, "#player-stats-3-rating", "–")
    assert has_element?(view, "#player-stats-3-avg-score", "–")
    assert has_element?(view, "#player-stats-3-sparkline-empty")
  end

  test "single rated game still produces a sparkline and placement chart dot", %{conn: conn} do
    lb = leaderboard_fixture(%{name: "Single Board", year: 2026})
    p = unique_player("OneGame")
    pool = player_pool(p, "solo")

    g = play(lb, ~U[2026-05-01 12:00:00Z], yonma_specs(p, 1, 45_000, 300, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}")

    assert has_element?(view, "#player-stats-4-sparkline-line")
    assert has_element?(view, "#player-stats-4-sparkline-year-label-2026", "2026")
    refute has_element?(view, "#player-stats-4-sparkline-year-label-2025")
    assert has_element?(view, "#placement-chart-point-#{g.id}")
    refute has_element?(view, "#placement-chart-line")

    view |> element("#table-size-3") |> render_click()
    assert has_element?(view, "#player-stats-3-sparkline-empty")
    assert has_element?(view, "#placement-chart-empty")
  end

  test "rating sparkline shows one year tick per year along the x axis", %{conn: conn} do
    lb = leaderboard_fixture(%{name: "MultiYear Board", year: 2026})
    p = unique_player("Yearly")
    pool = player_pool(p, "yearly")

    play(lb, ~U[2024-11-10 12:00:00Z], yonma_specs(p, 1, 42_000, 100, pool))
    play(lb, ~U[2024-12-20 12:00:00Z], yonma_specs(p, 2, 30_000, 0, pool))
    play(lb, ~U[2025-03-05 12:00:00Z], yonma_specs(p, 3, 20_000, -50, pool))
    play(lb, ~U[2026-01-15 12:00:00Z], yonma_specs(p, 4, 10_000, -100, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}")

    assert has_element?(view, "#player-stats-4-sparkline-year-label-2024", "2024")
    assert has_element?(view, "#player-stats-4-sparkline-year-label-2025", "2025")
    assert has_element?(view, "#player-stats-4-sparkline-year-label-2026", "2026")
    assert has_element?(view, "#player-stats-4-sparkline-year-tick-2024")
    assert has_element?(view, "#player-stats-4-sparkline-year-tick-2025")
    assert has_element?(view, "#player-stats-4-sparkline-year-tick-2026")
    refute has_element?(view, "#player-stats-4-sparkline-year-label-2027")

    # 2025 tick sits to the right of 2024 and left of 2026 on the x axis
    x_for = fn year ->
      view
      |> element("#player-stats-4-sparkline-year-tick-#{year}")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("x1")
      |> List.first()
      |> String.to_float()
    end

    assert x_for.(2024) < x_for.(2025)
    assert x_for.(2025) < x_for.(2026)
  end

  test "table=3 / table=4 query params link directly to that view", %{conn: conn} do
    lb = leaderboard_fixture(%{name: "Deep Link Club 2026", year: 2026, ruleset: :qcr_2026})
    p = unique_player("DeepLinker")
    pool = player_pool(p, "deep")

    y = play(lb, ~U[2026-04-01 12:00:00Z], yonma_specs(p, 1, 42_000, 300, pool))
    s = play(lb, ~U[2026-04-02 12:00:00Z], sanma_specs(p, 2, 32_000, -50, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}?table=3")

    assert has_element?(view, "#table-size-3.btn-primary")
    assert has_element?(view, "#player-stats-3")
    refute has_element?(view, "#player-stats-4")
    assert has_element?(view, "#placement-chart-point-#{s.id}")
    refute has_element?(view, "#placement-chart-point-#{y.id}")
    assert has_element?(view, "#player-games #game-#{s.id}-player-#{p.id}")
    refute has_element?(view, "#player-games #game-#{y.id}-player-#{p.id}")

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}?table=4")

    assert has_element?(view, "#table-size-4.btn-primary")
    assert has_element?(view, "#player-stats-4")
    refute has_element?(view, "#player-stats-3")
    assert has_element?(view, "#placement-chart-point-#{y.id}")
    refute has_element?(view, "#placement-chart-point-#{s.id}")

    # links always carry the explicit table param, so any view is copy-pasteable,
    # and secondary controls preserve the current selection
    href_of = fn selector ->
      view
      |> element(selector)
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("href")
      |> List.first()
    end

    assert href_of.("#table-size-4") =~ "table=4"
    assert href_of.("#table-size-3") =~ "table=3"
    assert href_of.("#trend-window-10") =~ "table=4"
  end

  test "player links in game cards land on the matching table size view", %{conn: conn} do
    lb = leaderboard_fixture(%{name: "Linked Nav 2026", year: 2026})
    p = unique_player("LinkHost")
    pool = player_pool(p, "linknav")
    opp = Enum.at(pool, 1)

    play(lb, ~U[2026-04-01 12:00:00Z], yonma_specs(p, 1, 42_000, 200, pool))
    g3 = play(lb, ~U[2026-04-02 12:00:00Z], sanma_specs(p, 2, 32_000, -50, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}?table=3")

    href =
      view
      |> element("#player-games #game-#{g3.id}-player-#{opp.id} a")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("href")
      |> List.first()

    assert href == "/players/#{opp.id}?table=3"

    {:ok, opp_view, _html} = live(conn, href)

    assert has_element?(opp_view, "#player-name", "linknav-opp-1")
    assert has_element?(opp_view, "#table-size-3.btn-primary")
    assert has_element?(opp_view, "#player-stats-3")
    refute has_element?(opp_view, "#player-stats-4")
    assert has_element?(opp_view, "#player-games #game-#{g3.id}-player-#{opp.id}.ring-1")
  end

  test "Open Graph tags describe both ratings and the latest board's standings", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    club_name = "OG Club 2026 #{sfx}"
    friendly_name = "OG Friendly 2026 #{sfx}"
    club = leaderboard_fixture(%{name: club_name, year: 2026, type: :club})
    friendly = leaderboard_fixture(%{name: friendly_name, year: 2026, type: :friendly})

    p = unique_player("OGPlayer")
    pool = player_pool(p, "og")

    # most recent game is on the friendly board, but club is preferred
    play(friendly, ~U[2026-06-01 12:00:00Z], yonma_specs(p, 4, 12_000, -300, pool))
    play(club, ~U[2026-04-01 12:00:00Z], yonma_specs(p, 1, 42_000, 200, pool))
    play(club, ~U[2026-04-02 12:00:00Z], sanma_specs(p, 3, 18_000, -65, pool))

    {:ok, _view, html} = live(conn, ~p"/players/#{p.id}?table=3")

    meta = fn selector ->
      html
      |> LazyHTML.from_fragment()
      |> LazyHTML.filter(selector)
      |> LazyHTML.attribute("content")
      |> List.first()
    end

    rating4 = Map.fetch!(Ratings.current_ratings([p.id], 4), p.id)
    rating3 = Map.fetch!(Ratings.current_ratings([p.id], 3), p.id)

    assert meta.("meta[property='og:title']") == "OGPlayer"
    assert meta.("meta[property='og:site_name']") == "Queen City Riichi"
    assert meta.("meta[property='og:type']") == "profile"
    assert meta.("meta[name='theme-color']") == "#c90a2d"
    assert meta.("meta[property='og:url']") =~ "/players/#{p.id}"

    # meta tags are table-toggle independent: sanma is requested, both appear
    assert meta.("meta[property='og:description']") ==
             "四 #{display_skill(rating4)} · 三 #{display_skill(rating3)}\n" <>
               "#{club_name}\n" <>
               "    四 #1 (+20.0 / 1 hanchan)\n" <>
               "    三 #3 (-6.5 / 1 hanchan)"
  end

  test "Open Graph board lines indent only the played sizes with fractional hanchan", %{
    conn: conn
  } do
    club =
      leaderboard_fixture(%{
        name: "OG Partial #{System.unique_integer([:positive])}",
        type: :club
      })

    p = unique_player("OGPartial")
    pool = player_pool(p, "ogp")

    # one East-only (0.5 hanchan) + one hanchan (1 hanchan) = 1.5 hanchan total
    play(club, ~U[2026-04-01 12:00:00Z], yonma_specs(p, 1, 40_000, 100, pool), rounds: 1)
    play(club, ~U[2026-04-02 12:00:00Z], yonma_specs(p, 1, 40_000, 35, pool), rounds: 2)

    {:ok, _view, html} = live(conn, ~p"/players/#{p.id}")

    description =
      html
      |> LazyHTML.from_fragment()
      |> LazyHTML.filter("meta[property='og:description']")
      |> LazyHTML.attribute("content")
      |> List.first()

    lines = String.split(description, "\n")

    assert length(lines) == 3
    assert Enum.at(lines, 1) == club.name
    assert Enum.at(lines, 2) == "    四 #1 (+13.5 / 1.5 hanchan)"
  end

  test "placement trend supports 10/20/50 windows and stars only 1st places at >= 2x target", %{
    conn: conn
  } do
    lb = leaderboard_fixture(%{name: "Trend Club 2026", year: 2026, ruleset: :qcr_2026})
    p = unique_player("Trendster")
    pool = player_pool(p, "trend")
    base = ~U[2026-04-01 00:00:00Z]

    games =
      for i <- 1..22 do
        {rank, points} = if i == 1, do: {1, 60_000}, else: {2, 30_000}
        play(lb, DateTime.add(base, i * 60, :second), yonma_specs(p, rank, points, 20, pool))
      end

    g23 = play(lb, DateTime.add(base, 23 * 60, :second), yonma_specs(p, 1, 50_000, 500, pool))
    g24 = play(lb, DateTime.add(base, 24 * 60, :second), yonma_specs(p, 1, 49_900, 490, pool))
    g25 = play(lb, DateTime.add(base, 25 * 60, :second), yonma_specs(p, 2, 51_000, 510, pool))

    g1 = hd(games)
    [g5, g6] = Enum.slice(games, 4, 2)
    [g15, g16] = Enum.slice(games, 14, 2)

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}")

    # default window is 20 (games 6..25)
    assert has_element?(view, "#trend-window-20.btn-primary")
    assert has_element?(view, "#table-size-4.btn-primary")
    assert has_element?(view, "#placement-chart-point-#{g6.id}")
    assert has_element?(view, "#placement-chart-point-#{g25.id}")
    refute has_element?(view, "#placement-chart-point-#{g5.id}")
    refute has_element?(view, "#placement-chart-star-#{g1.id}")
    assert has_element?(view, "#placement-chart-line")
    refute has_element?(view, "#placement-chart-avg-line")

    # star rules: g23 == 50k & 1st -> star replaces dot; g24 < 50k -> dot; g25 > 50k but rank 2 -> dot
    assert has_element?(view, "#placement-chart-star-#{g23.id} path.fill-primary")
    refute has_element?(view, "#placement-chart-point-#{g23.id}")
    refute has_element?(view, "#placement-chart-summary")
    refute has_element?(view, "#placement-chart-star-#{g24.id}")
    assert has_element?(view, "#placement-chart-point-#{g24.id}")
    refute has_element?(view, "#placement-chart-star-#{g25.id}")

    # star is centered on the point itself (same y as another rank-1 dot), not above it
    dot_cy =
      view
      |> element("#placement-chart-point-#{g24.id}")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("cy")
      |> List.first()

    star_transform =
      view
      |> element("#placement-chart-star-#{g23.id} path")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("transform")
      |> List.first()

    assert star_transform =~ ", #{dot_cy})"

    # switch to 10-game window (games 16..25)
    view |> element("#trend-window-10") |> render_click()
    assert has_element?(view, "#trend-window-10.btn-primary")
    assert has_element?(view, "#placement-chart-point-#{g16.id}")
    refute has_element?(view, "#placement-chart-point-#{g15.id}")

    # switch to 50-game window -> all 25 shown including g1 as a star
    view |> element("#trend-window-50") |> render_click()
    refute has_element?(view, "#placement-chart-point-#{g1.id}")
    assert has_element?(view, "#placement-chart-star-#{g1.id}")
  end

  test "star threshold follows ruleset target score (WRC 30k target -> 60k star)", %{conn: conn} do
    wrc_lb = leaderboard_fixture(%{name: "WRC 2025 Test", year: 2025, ruleset: :wrc_2025})
    qcr_lb = leaderboard_fixture(%{name: "QCR 2026 Test", year: 2026, ruleset: :qcr_2026})
    p = unique_player("RulesetStar")
    pool = player_pool(p, "ruleset")

    wrc_game =
      play(wrc_lb, ~U[2026-03-01 12:00:00Z], yonma_specs(p, 1, 55_000, 500, pool))

    qcr_game =
      play(qcr_lb, ~U[2026-03-02 12:00:00Z], yonma_specs(p, 1, 55_000, 500, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}")

    # 55k exceeds 50k (QCR target 25k * 2) but falls short of 60k (WRC target 30k * 2)
    refute has_element?(view, "#placement-chart-star-#{wrc_game.id}")
    assert has_element?(view, "#placement-chart-star-#{qcr_game.id}")
  end

  test "shared table switch updates stats, sparkline, trend, and 70k sanma star threshold",
       %{conn: conn} do
    lb = leaderboard_fixture(%{name: "Mixed Club 2026", year: 2026, ruleset: :qcr_2026})
    p = unique_player("MixedPlayer")
    pool = player_pool(p, "mixed")

    y4 = play(lb, ~U[2026-04-01 12:00:00Z], yonma_specs(p, 1, 42_000, 300, pool))
    s1 = play(lb, ~U[2026-04-02 12:00:00Z], sanma_specs(p, 1, 70_000, 300, pool))
    s2 = play(lb, ~U[2026-04-03 12:00:00Z], sanma_specs(p, 1, 55_000, 200, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}?trend_window=10")

    # defaults to yonma when player has yonma games
    assert has_element?(view, "#table-size-4.btn-primary")
    assert has_element?(view, "#player-stats-4-games", "1")
    assert has_element?(view, "#placement-chart-point-#{y4.id}")
    assert has_element?(view, "#player-games #game-#{y4.id}-player-#{p.id}")
    refute has_element?(view, "#player-games #game-#{s1.id}-player-#{p.id}")
    refute has_element?(view, "#placement-chart-star-#{s1.id}")

    view |> element("#table-size-3") |> render_click()

    assert has_element?(view, "#table-size-3.btn-primary")
    assert has_element?(view, "#player-stats-3-games", "2")
    refute has_element?(view, "#player-stats-4")
    assert has_element?(view, "#player-stats-3-sparkline-line")

    # recent games run off the same switch
    assert has_element?(view, "#player-games #game-#{s1.id}-player-#{p.id}")
    assert has_element?(view, "#player-games #game-#{s2.id}-player-#{p.id}")
    refute has_element?(view, "#player-games #game-#{y4.id}-player-#{p.id}")

    # trend window selection is preserved when switching table size
    assert has_element?(view, "#trend-window-10.btn-primary")

    refute has_element?(view, "#placement-chart-point-#{s1.id}")
    refute has_element?(view, "#placement-chart-point-#{y4.id}")
    assert has_element?(view, "#placement-chart-star-#{s1.id}")

    # 55k would star on yonma (50k) but not sanma (70k)
    refute has_element?(view, "#placement-chart-star-#{s2.id}")
    assert has_element?(view, "#placement-chart-point-#{s2.id}")
  end

  test "profile defaults to sanma when player only has sanma games", %{conn: conn} do
    lb = leaderboard_fixture(%{name: "Sanma Only Board", year: 2026, ruleset: :qcr_2026})
    p = unique_player("SanmaOnly")
    pool = player_pool(p, "sanmaonly")

    s = play(lb, ~U[2026-04-01 12:00:00Z], sanma_specs(p, 1, 72_000, 300, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}")

    assert has_element?(view, "#table-size-3.btn-primary")
    assert has_element?(view, "#player-stats-3-games", "1")
    refute has_element?(view, "#player-stats-4")
    refute has_element?(view, "#placement-chart-point-#{s.id}")
    assert has_element?(view, "#placement-chart-star-#{s.id}")
  end

  test "recent games follow the shared table toggle with highlight and links", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    name26 = "Club 2026 #{sfx}"
    lb26 = leaderboard_fixture(%{name: name26, year: 2026, type: :club})
    slug26 = Recase.to_kebab(name26)

    p = unique_player("GamesPlayer")
    pool = player_pool(p, "games")

    g4 = play(lb26, ~U[2026-04-03 12:00:00Z], yonma_specs(p, 1, 44_000, 200, pool))
    g3 = play(lb26, ~U[2026-04-04 12:00:00Z], sanma_specs(p, 2, 31_000, -30, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{p.id}")

    refute has_element?(view, "#player-leaderboards")
    refute has_element?(view, "#player-games-filter-all")

    # default yonma: only the yonma game in recent games, player row highlighted
    assert has_element?(view, "#player-games #game-#{g4.id}-player-#{p.id}.ring-1")
    refute has_element?(view, "#player-games #game-#{g3.id}-player-#{p.id}")
    refute has_element?(view, "#player-games #game-#{g4.id}-player-#{Enum.at(pool, 1).id}.ring-1")
    assert has_element?(view, "#player-games a[href='/leaderboards/#{slug26}']", name26)
    refute has_element?(view, "#player-games-empty:only-child")

    assert has_element?(
             view,
             "#player-games a[href='/players/#{Enum.at(pool, 1).id}?table=4']"
           )

    # switching shared toggle to sanma swaps recent games along with stats and trend
    view |> element("#table-size-3") |> render_click()
    assert has_element?(view, "#player-games #game-#{g3.id}-player-#{p.id}.ring-1")
    refute has_element?(view, "#player-games #game-#{g4.id}-player-#{p.id}")
    assert has_element?(view, "#placement-chart-point-#{g3.id}")
    refute has_element?(view, "#placement-chart-point-#{g4.id}")
    assert has_element?(view, "#player-stats-3")

    assert has_element?(
             view,
             "#player-games a[href='/players/#{Enum.at(pool, 1).id}?table=3']"
           )

    # back to yonma
    view |> element("#table-size-4") |> render_click()
    assert has_element?(view, "#player-games #game-#{g4.id}-player-#{p.id}")
    refute has_element?(view, "#player-games #game-#{g3.id}-player-#{p.id}")
  end

  test "navigating to an opponent's profile swaps header, stats, and streamed games", %{
    conn: conn
  } do
    lb = leaderboard_fixture(%{name: "Nav Board", year: 2026})
    a = unique_player("AlphaNav")
    b = unique_player("BetaNav")
    pool = player_pool(a, "nav")

    shared =
      play(lb, ~U[2026-04-01 12:00:00Z], [
        {a, 1, 42_000, 150},
        {b, 2, 32_000, 50},
        {Enum.at(pool, 1), 3, 22_000, -50},
        {Enum.at(pool, 2), 4, 12_000, -150}
      ])

    # a-only game that b does not participate in
    a_only = play(lb, ~U[2026-04-02 12:00:00Z], yonma_specs(a, 2, 28_000, -10, pool))

    {:ok, view, _html} = live(conn, ~p"/players/#{a.id}")
    assert has_element?(view, "#player-name", "AlphaNav")
    assert has_element?(view, "#player-games #game-#{a_only.id}-player-#{a.id}")

    # shared game contains b's live-navigate profile link inside its game card
    assert has_element?(
             view,
             "#game-#{shared.id}-player-#{b.id} a[href='/players/#{b.id}?table=4'][data-phx-link='redirect']"
           )

    {:ok, view_b, _html_b} = live_redirect(view, to: ~p"/players/#{b.id}?table=4")

    assert has_element?(view_b, "#player-name", "BetaNav")
    assert has_element?(view_b, "#table-size-4.btn-primary")
    refute has_element?(view_b, "#player-name", "AlphaNav")
    refute has_element?(view_b, "#player-games #game-#{a_only.id}-player-#{a.id}")
    assert has_element?(view_b, "#player-games #game-#{shared.id}-player-#{b.id}.ring-1")
  end

  test "in-place param change to another player id resets assigns and game stream without remount",
       %{conn: conn} do
    lb = leaderboard_fixture(%{name: "Swap Board", year: 2026})
    a = unique_player("SwapA")
    b = unique_player("SwapB")
    pool = player_pool(a, "swap")

    a_game = play(lb, ~U[2026-04-01 12:00:00Z], yonma_specs(a, 1, 42_000, 150, pool))

    b_game =
      play(lb, ~U[2026-04-02 12:00:00Z], [
        {b, 1, 39_000, 100},
        {Enum.at(pool, 1), 2, 31_000, 20},
        {Enum.at(pool, 2), 3, 21_000, -40},
        {Enum.at(pool, 3), 4, 15_000, -80}
      ])

    {:ok, view, _html} = live(conn, ~p"/players/#{a.id}")
    assert has_element?(view, "#player-name", "SwapA")
    assert has_element?(view, "#player-games #game-#{a_game.id}-player-#{a.id}")

    # render_patch runs handle_params on the same mounted process (no remount)
    render_patch(view, ~p"/players/#{b.id}")

    assert has_element?(view, "#player-name", "SwapB")
    assert has_element?(view, "#player-games #game-#{b_game.id}-player-#{b.id}.ring-1")
    refute has_element?(view, "#player-games #game-#{a_game.id}-player-#{a.id}")
    assert has_element?(view, "#player-games a", "Swap Board")

    # filter URL params also update via handle_params on the same process
    render_patch(view, ~p"/players/#{b.id}?table=4")
    assert has_element?(view, "#player-games #game-#{b_game.id}-player-#{b.id}")
  end

  test "raises Ecto.NoResultsError (HTTP 404) for missing or non-numeric player ids", %{
    conn: conn
  } do
    assert Plug.Exception.status(%Ecto.NoResultsError{}) == 404

    assert_raise Ecto.NoResultsError, fn -> get(conn, "/players/99999999") end
    assert_raise Ecto.NoResultsError, fn -> get(conn, "/players/not-a-number") end
    assert_raise Ecto.NoResultsError, fn -> get(conn, "/players/12abc") end
    assert_raise Ecto.NoResultsError, fn -> get(conn, "/players/-5") end
    assert_raise Ecto.NoResultsError, fn -> live(conn, "/players/abc") end
  end

  describe "display name editing" do
    defp signed_in(conn, player), do: init_test_session(conn, %{"player_id" => player.id})

    defp og_title(html) do
      html
      |> LazyHTML.from_fragment()
      |> LazyHTML.filter("meta[property='og:title']")
      |> LazyHTML.attribute("content")
      |> List.first()
    end

    test "owner renames in place with trimming", %{conn: conn} do
      p = unique_player("Before Name")
      {:ok, view, _html} = live(signed_in(conn, p), ~p"/players/#{p.id}")

      assert has_element?(view, "#edit-name-btn")

      view
      |> element("#edit-name-btn")
      |> render_click()

      assert has_element?(view, "#player-name-input")

      view
      |> element("#rename-player-form")
      |> render_submit(%{"player" => %{"name" => "  After Name  "}})

      assert has_element?(view, "#player-name", "After Name")
      refute has_element?(view, "#player-name-input")
      assert Records.get_player!(p.id).name == "After Name"
    end

    test "cancel exits edit mode without touching the name", %{conn: conn} do
      p = unique_player("Steady Name")
      {:ok, view, _html} = live(signed_in(conn, p), ~p"/players/#{p.id}")

      view |> element("#edit-name-btn") |> render_click()
      view |> element("#cancel-name-btn") |> render_click()

      assert has_element?(view, "#player-name", "Steady Name")
      refute has_element?(view, "#player-name-input")
      assert Records.get_player!(p.id).name == "Steady Name"
    end

    test "invalid names show inline errors and stay editable", %{conn: conn} do
      p = unique_player("Good Name")
      {:ok, view, _html} = live(signed_in(conn, p), ~p"/players/#{p.id}")

      view |> element("#edit-name-btn") |> render_click()

      too_short =
        view |> element("#rename-player-form") |> render_submit(%{"player" => %{"name" => "x"}})

      assert too_short =~ "at least 2 character(s)"

      blank =
        view |> element("#rename-player-form") |> render_submit(%{"player" => %{"name" => "   "}})

      assert blank =~ "can&#39;t be blank"

      assert has_element?(view, "#player-name-input")
      assert Records.get_player!(p.id).name == "Good Name"
    end

    test "club admins get the pencil on other players' profiles", %{conn: conn} do
      admin = unique_player("Admin Ann", discord_uid: 101)
      target = unique_player("Target Tom")

      {:ok, view, _html} = live(signed_in(conn, admin), ~p"/players/#{target.id}")
      assert has_element?(view, "#edit-name-btn")

      view
      |> element("#edit-name-btn")
      |> render_click()

      view
      |> element("#rename-player-form")
      |> render_submit(%{"player" => %{"name" => "Renamed Tom"}})

      assert has_element?(view, "#player-name", "Renamed Tom")
      assert Records.get_player!(target.id).name == "Renamed Tom"
      assert Records.get_player!(admin.id).name == "Admin Ann"
    end

    test "non-admin visitors and other players get no edit affordance", %{conn: conn} do
      alice = unique_player("Alice Own")

      {:ok, anon_view, _} = live(conn, ~p"/players/#{alice.id}")
      refute has_element?(anon_view, "#edit-name-btn")

      {:ok, bob_view, _} =
        live(signed_in(conn, unique_player("Bob Other")), ~p"/players/#{alice.id}")

      refute has_element?(bob_view, "#edit-name-btn")

      # server-side gates hold even without the UI
      bob_view |> render_click("edit-name")
      refute has_element?(bob_view, "#player-name-input")

      bob_view |> render_click("save-name", %{"player" => %{"name" => "pwned"}})
      refute has_element?(bob_view, "#player-name-input")
      assert Records.get_player!(alice.id).name == "Alice Own"
    end

    test "rename refreshes og:title on the next page load", %{conn: conn} do
      p = unique_player("Meta Before")
      {:ok, view, _html} = live(signed_in(conn, p), ~p"/players/#{p.id}")

      view |> element("#edit-name-btn") |> render_click()

      view
      |> element("#rename-player-form")
      |> render_submit(%{"player" => %{"name" => "Meta After"}})

      {:ok, _reloaded, html} = live(signed_in(conn, p), ~p"/players/#{p.id}")
      assert og_title(html) == "Meta After"
    end
  end
end
