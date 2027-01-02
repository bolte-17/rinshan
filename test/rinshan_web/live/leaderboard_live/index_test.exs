defmodule RinshanWeb.LeaderboardLive.IndexTest do
  use RinshanWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import RinshanWeb.CoreComponents, only: [display_skill: 1, display_skill_delta: 1]

  alias Rinshan.Records
  alias Rinshan.Records.Ratings
  alias Rinshan.Records.Sheets.ImportWorker
  alias Rinshan.RecordsFixtures

  defp score(tag, rank, seat, points) do
    score(tag, rank, seat, points, 0)
  end

  defp score(tag, rank, seat, points, plus_minus_tenths) do
    %{
      seat: seat,
      points: points,
      penalty: 0,
      rank: rank,
      uma: 0,
      plus_minus_tenths: plus_minus_tenths,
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

  test "shows eligibility above select, ruleset and end date below it, for club boards", %{
    conn: conn
  } do
    club =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Club 2027",
        type: :club,
        ruleset: :qcr_2027,
        year: 2027,
        end_date: ~D[2027-12-19]
      })

    record_game(club, ~U[2027-04-01 19:00:00Z])

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(club.name)}")

    assert has_element?(view, "#leaderboard-ruleset a[href='/ruleset']", "QCR 2027")
    assert has_element?(view, "#leaderboard-ruleset", "Ruleset:")
    assert has_element?(view, "#leaderboard-ruleset", "Ends: Dec 19 2027")
    assert has_element?(view, "#club-eligibility summary", "Club game eligibility requirements")
    refute has_element?(view, "#club-eligibility[open]")

    # content is present in the DOM (native <details> controls visibility client-side)
    assert has_element?(
             view,
             "#club-eligibility",
             "For a game to count toward the club leaderboard"
           )

    assert has_element?(view, "#club-eligibility", "club-hosted in-person meetup")
    assert has_element?(view, "#club-eligibility", "All players agree")
    assert has_element?(view, "#club-eligibility", "before the game starts")
    assert has_element?(view, "#club-eligibility", "All players must understand the")
    assert has_element?(view, "#club-eligibility", "furiten")
    assert has_element?(view, "#club-eligibility a[href='/ruleset']", "leaderboard ruleset")

    assert block_order(view) == [
             "h1",
             "club-eligibility",
             "leaderboard-select-form",
             "leaderboard-ruleset"
           ]
  end

  test "friendly boards also show eligibility (linking latest ruleset) and default end date",
       %{conn: conn} do
    friendly =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Friendly 2026",
        type: :friendly,
        ruleset: :qcr_2026,
        year: 2026,
        end_date: nil
      })

    record_game(friendly, ~U[2026-05-01 19:00:00Z])

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(friendly.name)}")

    assert has_element?(view, "#leaderboard-ruleset a[href='/ruleset-2026']", "QCR 2026")
    assert has_element?(view, "#leaderboard-ruleset", "Ends: Dec 31 2026")
    assert has_element?(view, "#club-eligibility")
    assert has_element?(view, "#club-eligibility a[href='/ruleset']", "leaderboard ruleset")
    refute has_element?(view, "#club-eligibility a[href='/ruleset-2026']")

    assert block_order(view) == [
             "h1",
             "club-eligibility",
             "leaderboard-select-form",
             "leaderboard-ruleset"
           ]
  end

  test "board select is solid-backed and prominent, with ruleset/end date stacked beside it", %{
    conn: conn
  } do
    board =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Club 2027",
        year: 2027,
        end_date: ~D[2027-12-19]
      })

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(board.name)}")

    assert has_element?(view, "#leaderboard-select-form select.select.bg-base-100.text-lg")
    refute has_element?(view, "#leaderboard-select-form select.select-ghost")
    refute has_element?(view, "#leaderboard-select-form select.select-sm")

    # DOM order is select, metadata, size toggle: stacked full-width on narrow
    # screens (metadata as a horizontal row, toggle buttons expanding to fill),
    # laid out side by side from sm: up.
    assert has_element?(view, "form#leaderboard-select-form.w-full + #leaderboard-ruleset")

    assert has_element?(
             view,
             "#leaderboard-ruleset + div[role='group'][aria-label='Table size']"
           )

    assert has_element?(
             view,
             "div[role='group'][aria-label='Table size'] a.flex-1"
           )
  end

  defp block_order(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("h1, #club-eligibility, #leaderboard-select-form, #leaderboard-ruleset")
    |> Enum.map(fn el ->
      case LazyHTML.attribute(el, "id") do
        [id | _] -> id
        _ -> "h1"
      end
    end)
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

  test "player names link to their player profile pages in rankings and game cards", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    leaderboard = RecordsFixtures.leaderboard_fixture(%{year: 2026})
    game = record_game(leaderboard, ~U[2026-04-01 19:00:00Z])

    {:ok, sanma_game} =
      Records.record_game(leaderboard, %{
        played_at: ~U[2026-04-02 19:00:00Z],
        rounds: 2,
        scores: [
          score("sanma-ace-#{sfx}", 1, :east, 41_000),
          score("sanma-two-#{sfx}", 2, :south, 30_000),
          score("sanma-three-#{sfx}", 3, :west, 20_000)
        ]
      })

    alpha = Enum.find(game.scores, &(&1.player.discord_id == "alpha"))
    ace = Enum.find(sanma_game.scores, &(&1.player.discord_id == "sanma-ace-#{sfx}"))

    {:ok, view, _html} =
      live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")

    # default: yonma table shown, sanma hidden; links carry table=4
    assert has_element?(
             view,
             "#leaderboard-#{leaderboard.id}-4 a[href='/players/#{alpha.player_id}?table=4']"
           )

    assert has_element?(
             view,
             "#game-#{game.id}-player-#{alpha.player_id} a[href='/players/#{alpha.player_id}?table=4']"
           )

    refute has_element?(view, "#leaderboard-#{leaderboard.id}-3")
    refute has_element?(view, "#game-#{sanma_game.id}-player-#{ace.player_id}")

    # page-level toggle switches rankings AND latest games together
    render_patch(view, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}?table=3")

    assert has_element?(view, "#board-table-3.btn-primary")

    assert has_element?(
             view,
             "#leaderboard-#{leaderboard.id}-3 a[href='/players/#{ace.player_id}?table=3']"
           )

    assert has_element?(
             view,
             "#game-#{sanma_game.id}-player-#{ace.player_id} a[href='/players/#{ace.player_id}?table=3']"
           )

    refute has_element?(view, "#game-#{game.id}-player-#{alpha.player_id}")
  end

  test "final score tooltips break down raw, oka/uma, and chombo terms", %{conn: conn} do
    leaderboard = RecordsFixtures.leaderboard_fixture(%{name: "Club 2026", year: 2026})

    {:ok, game} =
      Records.record_game(leaderboard, %{
        played_at: ~U[2026-04-01 19:00:00Z],
        rounds: 2,
        scores: [
          # raw 13.3 plus 30.0 oka/uma
          Map.merge(score("tip-first", 1, :east, 43_300, 433), %{uma: 30}),
          # exactly two terms, so the -15.0 tail is the uma, not a chombo
          Map.merge(score("tip-second", 2, :south, 20_000, -250), %{uma: -15}),
          # zero uma keeps its term so a chombo always sits third
          Map.merge(score("tip-chombo", 3, :west, 36_300, -37), %{penalty: -10}),
          # raw only, no adjustments: no tooltip
          score("tip-plain", 4, :north, 20_000, -100)
        ]
      })

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")
    ids = Map.new(game.scores, &{&1.player.discord_id, &1.player_id})
    rendered = render(view)

    tooltip = fn tag ->
      LazyHTML.from_fragment(rendered)
      |> LazyHTML.query_by_id("game-#{game.id}-player-#{ids[tag]}-final")
      |> LazyHTML.attribute("title")
      |> List.first()
    end

    assert tooltip.("tip-first") == "13.3 + 30.0"
    assert tooltip.("tip-second") == "-10.0 - 15.0"
    assert tooltip.("tip-chombo") == "6.3 + 0.0 - 10.0"
    assert tooltip.("tip-plain") == nil

    assert has_element?(
             view,
             "#game-#{game.id}-player-#{ids["tip-second"]}-final.decoration-dotted"
           )

    refute has_element?(
             view,
             "#game-#{game.id}-player-#{ids["tip-plain"]}-final.decoration-dotted"
           )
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

    {:ok, _view, html} =
      live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}?table=3")

    # sanma board pending its refresh: ratings render as "–", no crash
    assert html =~ "–"
  end

  test "ranking player names use game-card link styling (default text until hover)", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    leaderboard = RecordsFixtures.leaderboard_fixture(%{year: 2026})
    game = record_tagged_game(leaderboard, ~U[2026-04-01 19:00:00Z], "link#{sfx}")

    alpha_id = Enum.find(game.scores, &(&1.player.discord_id == "link#{sfx}-alpha")).player_id
    selector = "#leaderboard-#{leaderboard.id}-4-player-#{alpha_id}"

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")

    assert has_element?(view, selector)
    refute has_element?(view, "#{selector}.text-primary")

    class =
      view
      |> element(selector)
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("class")
      |> List.first()

    assert class == "link link-hover no-underline hover:underline hover:text-primary"
  end

  test "Avg has its own column; rating tooltip shows Jan 1 delta", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    prefix = "yr#{sfx}"

    lb25 = RecordsFixtures.leaderboard_fixture(%{year: 2025})
    lb26 = RecordsFixtures.leaderboard_fixture(%{year: 2026})

    tags = for name <- ~w(alpha beta gamma delta rookie), do: "#{prefix}-#{name}"

    # 2025 games establish alpha's rating entering 2026
    {:ok, _g25a} =
      Records.record_game(lb25, %{
        played_at: ~U[2025-12-15 19:00:00Z],
        rounds: 2,
        scores: [
          score(Enum.at(tags, 0), 1, :east, 40_000, 1200),
          score(Enum.at(tags, 1), 2, :south, 30_000, -200),
          score(Enum.at(tags, 2), 3, :west, 22_000, -300),
          score(Enum.at(tags, 3), 4, :north, 18_000, -700)
        ]
      })

    {:ok, g25b} =
      Records.record_game(lb25, %{
        played_at: ~U[2025-12-28 19:00:00Z],
        rounds: 2,
        scores: [
          score(Enum.at(tags, 1), 1, :east, 38_000, 900),
          score(Enum.at(tags, 0), 2, :south, 31_000, 100),
          score(Enum.at(tags, 2), 3, :west, 24_000, -100),
          score(Enum.at(tags, 3), 4, :north, 17_000, -900)
        ]
      })

    # 2026 games on lb26: rookie joins in 2026 (no pre-2026 rating)
    {:ok, g26a} =
      Records.record_game(lb26, %{
        played_at: ~U[2026-02-10 19:00:00Z],
        rounds: 1,
        scores: [
          score(Enum.at(tags, 0), 1, :east, 43_000, 800),
          score(Enum.at(tags, 1), 2, :south, 31_000, 100),
          score(Enum.at(tags, 2), 3, :west, 21_000, -200),
          score(Enum.at(tags, 3), 4, :north, 15_000, -700)
        ]
      })

    {:ok, g26b} =
      Records.record_game(lb26, %{
        played_at: ~U[2026-03-05 19:00:00Z],
        rounds: 1,
        scores: [
          score(Enum.at(tags, 1), 1, :east, 39_000, 600),
          score(Enum.at(tags, 2), 2, :south, 30_000, 200),
          score(Enum.at(tags, 0), 3, :west, 26_000, -100),
          score(Enum.at(tags, 4), 4, :north, 15_000, -100)
        ]
      })

    # a later game on a different 2026 board must not change lb26's shown rating
    other_lb = RecordsFixtures.leaderboard_fixture(%{year: 2026})
    record_tagged_game(other_lb, ~U[2026-03-20 19:00:00Z], "other#{sfx}")

    alpha_id = Enum.find(g26a.scores, &(&1.player.discord_id == Enum.at(tags, 0))).player_id
    rookie_id = Enum.find(g26b.scores, &(&1.player.discord_id == Enum.at(tags, 4))).player_id

    dec28_score = Enum.find(g25b.scores, &(&1.player_id == alpha_id))
    last_on_lb26 = Enum.find(g26b.scores, &(&1.player_id == alpha_id))

    expected_points =
      Ratings.ordinal_points({last_on_lb26.skill_mu, last_on_lb26.skill_sigma}) -
        Ratings.ordinal_points({dec28_score.skill_mu, dec28_score.skill_sigma})

    expected_rating_title = display_skill_delta(expected_points)

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(lb26.name)}")

    # Avg is a real column again; Total no longer carries it
    assert has_element?(view, "#leaderboard-#{lb26.id}-4 thead", "Avg")

    # alpha: total 70.0 over 1.0 hanchan -> avg +70.0
    avg_sel = "#leaderboard-#{lb26.id}-4-avg-#{alpha_id}"

    assert view
           |> element(avg_sel)
           |> render() =~ "+70.0"

    total_sel = "#leaderboard-#{lb26.id}-4-total-#{alpha_id}"
    assert has_element?(view, total_sel)
    refute has_element?(view, "#{total_sel}[title]")

    # East-only / tonpuu (rounds: 1) = half a hanchan -> doubled average:
    # rookie total -10.0 over 0.5 hanchan = -20.0
    half_row_avg =
      view |> element("#leaderboard-#{lb26.id}-4-avg-#{rookie_id}") |> render()

    assert half_row_avg =~ "-20.0"

    rating_sel = "#leaderboard-#{lb26.id}-4-rating-#{alpha_id}"
    assert has_element?(view, "#{rating_sel}[title='#{expected_rating_title}']")
    assert has_element?(view, "#{rating_sel}.decoration-dotted")

    # rookie debuted this year -> no baseline rating last year -> no tooltip or underline
    rookie_sel = "#leaderboard-#{lb26.id}-4-rating-#{rookie_id}"
    refute has_element?(view, "#{rookie_sel}[title]")
    refute has_element?(view, "#{rookie_sel}.decoration-dotted")
  end

  test "Rating column header explains the rating; cells are plain numbers", %{conn: conn} do
    leaderboard = RecordsFixtures.leaderboard_fixture(%{name: "Club 2026", year: 2026})
    game = record_game(leaderboard, ~U[2026-04-01 19:00:00Z])

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")

    assert has_element?(view, ~S|#rating-help-4[title*="Everyone starts at 0"]|)

    # short boards show no collapse control
    refute has_element?(view, "[phx-click='expand-rankings']")

    # one-game debuts stamp sigma ~8.2 (old rule suffixed "?" for most of any
    # roster); the cell must render the bare integer instead
    alpha = Enum.find(game.scores, &(&1.player.discord_id == "alpha"))
    points = Integer.to_string(Ratings.ordinal_points({alpha.skill_mu, alpha.skill_sigma}))

    rendered =
      view
      |> element("#leaderboard-#{leaderboard.id}-4-rating-#{alpha.player_id}")
      |> render()

    assert rendered =~ ~r/>\s*#{Regex.escape(points)}\s*</
    refute rendered =~ "?"

    render_patch(view, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}?table=3")
    assert has_element?(view, "#rating-help-3[title]")
    assert render(view) =~ "Hanchan"
  end

  test "show-all keeps the latest games section rendered", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    leaderboard = RecordsFixtures.leaderboard_fixture(%{year: 2026})

    dates = [
      ~U[2026-04-01 19:00:00Z],
      ~U[2026-04-02 19:00:00Z],
      ~U[2026-04-03 19:00:00Z],
      ~U[2026-04-04 19:00:00Z]
    ]

    for {date, n} <- Enum.with_index(dates, 1) do
      record_tagged_game(leaderboard, date, "keep#{sfx}-#{n}")
    end

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")
    [newest | _] = Records.get_leaderboard_games(leaderboard, player_count: 4)
    row_sel = "#game-#{newest.id}-player-#{hd(newest.scores).player_id}"

    assert has_element?(view, "#recent-games[phx-update='stream']")
    assert has_element?(view, row_sel)

    # regression: rows re-inserted into a stream on expand wiped the games list
    view |> element("[phx-click='expand-rankings']") |> render_click()
    assert has_element?(view, row_sel)

    view |> element("[phx-click='collapse-rankings']") |> render_click()
    assert has_element?(view, row_sel)

    # and the size toggle (patch + stream reset) must re-render games, not orphan them
    render_patch(view, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}?table=3")
    refute has_element?(view, row_sel)
  end

  test "long ranking lists collapse behind a show-all control", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    leaderboard = RecordsFixtures.leaderboard_fixture(%{year: 2026})

    # 4 games x 4 distinct players = 16 yonma rows (> @collapsible_rows)
    dates = [
      ~U[2026-04-01 19:00:00Z],
      ~U[2026-04-02 19:00:00Z],
      ~U[2026-04-03 19:00:00Z],
      ~U[2026-04-04 19:00:00Z]
    ]

    for {date, n} <- Enum.with_index(dates, 1) do
      record_tagged_game(leaderboard, date, "bulk#{sfx}-#{n}")
    end

    {:ok, view, _html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(leaderboard.name)}")
    wrapper = "#leaderboard-#{leaderboard.id}-4"

    assert has_element?(view, "#{wrapper}.max-h-80")
    assert has_element?(view, "[phx-click='expand-rankings']", "Show all 16")
    refute has_element?(view, "[phx-click='collapse-rankings']")

    view
    |> element("[phx-click='expand-rankings']")
    |> render_click()

    refute has_element?(view, "#{wrapper}.max-h-80")
    refute has_element?(view, "[phx-click='expand-rankings']")
    assert has_element?(view, "[phx-click='collapse-rankings']", "Show less")

    view
    |> element("[phx-click='collapse-rankings']")
    |> render_click()

    assert has_element?(view, "#{wrapper}.max-h-80")
    assert has_element?(view, "[phx-click='expand-rankings']", "Show all 16")
  end

  test "Open Graph tags list the top five players per table size", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    name = "OG Board #{sfx}"
    lb = RecordsFixtures.leaderboard_fixture(%{name: name, year: 2026})
    slug = Recase.to_kebab(name)

    og_score = fn tag, rank, tenths ->
      %{
        seat: Enum.at([:east, :south, :west, :north], rank - 1),
        points: 30_000,
        penalty: 0,
        uma: 0,
        rank: rank,
        plus_minus_tenths: tenths,
        player: %{discord_id: "og#{sfx}-#{tag}", name: "Og#{tag}"}
      }
    end

    # yonma totals: Og1 120.0, Og5 50.0, Og2 0.0, Og6 -20.0, Og3 -30.0, Og4 -70.0
    {:ok, _a} =
      Records.record_game(lb, %{
        played_at: ~U[2026-04-01 19:00:00Z],
        rounds: 2,
        scores: [
          og_score.("1", 1, 900),
          og_score.("2", 2, 100),
          og_score.("3", 3, -300),
          og_score.("4", 4, -700)
        ]
      })

    {:ok, _b} =
      Records.record_game(lb, %{
        played_at: ~U[2026-04-08 19:00:00Z],
        rounds: 2,
        scores: [
          og_score.("5", 1, 500),
          og_score.("6", 2, -200),
          og_score.("2", 3, -100),
          og_score.("1", 4, 300)
        ]
      })

    {:ok, _c} =
      Records.record_game(lb, %{
        played_at: ~U[2026-04-09 19:00:00Z],
        rounds: 2,
        scores: [
          og_score.("s1", 1, 400),
          og_score.("s2", 2, 0),
          og_score.("s3", 3, -400)
        ]
      })

    {:ok, _view, html} = live(conn, ~p"/leaderboards/#{slug}")

    assert meta_content(html, "meta[property='og:title']") == "#{name} Leaderboard"
    assert meta_content(html, "meta[property='og:url']") =~ "/leaderboards/#{slug}"

    assert meta_content(html, "meta[property='og:description']") == """
           四 #1 Og1 · #2 Og5 · #3 Og2 · #4 Og6 · #5 Og3
           三 #1 Ogs1 · #2 Ogs2 · #3 Ogs3\
           """
  end

  test "board with no games still has OG title but no description", %{conn: conn} do
    sfx = System.unique_integer([:positive])
    name = "Empty OG #{sfx}"
    lb = RecordsFixtures.leaderboard_fixture(%{name: name, year: 2026})

    {:ok, _view, html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(lb.name)}")

    assert meta_content(html, "meta[property='og:title']") == "#{name} Leaderboard"
    assert meta_content(html, "meta[property='og:description']") == nil
  end

  test "bare /leaderboards redirects to the newest board with data, club first", %{conn: conn} do
    sfx = System.unique_integer([:positive])

    _empty27 =
      RecordsFixtures.leaderboard_fixture(%{name: "Bare 2027 #{sfx}", year: 2027, type: :club})

    club26 =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Bare Club 2026 #{sfx}",
        year: 2026,
        type: :club
      })

    _friendly26 =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Bare Friendly 2026 #{sfx}",
        year: 2026,
        type: :friendly
      })

    _club25 =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Bare Club 2025 #{sfx}",
        year: 2025,
        type: :club
      })

    # only club26 has games; it must win over the newer-but-empty and the
    # same-year friendly
    record_game(club26, ~U[2026-04-01 19:00:00Z])

    assert {:error, {:redirect, %{to: to}}} = live(conn, ~p"/leaderboards")
    assert to == ~p"/leaderboards/#{Recase.to_kebab(club26.name)}"

    {:ok, _view, html} = live(conn, to)
    assert html =~ Recase.to_kebab(club26.name)
  end

  test "bare /leaderboards renders the default board when nothing has data", %{conn: conn} do
    sfx = System.unique_integer([:positive])

    _friendly =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Idle Friendly 2026 #{sfx}",
        year: 2026,
        type: :friendly
      })

    club =
      RecordsFixtures.leaderboard_fixture(%{
        name: "Idle Club 2026 #{sfx}",
        year: 2026,
        type: :club
      })

    {:ok, _view, html} = live(conn, ~p"/leaderboards")

    # no redirect: renders the newest board (club preferred), empty rankings
    assert meta_content(html, "meta[property='og:title']") == "#{club.name} Leaderboard"
    assert meta_content(html, "meta[property='og:description']") == nil
  end

  defp meta_content(html, selector) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.filter(selector)
    |> LazyHTML.attribute("content")
    |> List.first()
  end

  test "re-renders an open board when an import lands", %{conn: conn} do
    club = RecordsFixtures.leaderboard_fixture(%{name: "Club Refresh", year: 2027})

    {:ok, view, html} = live(conn, ~p"/leaderboards/#{Recase.to_kebab(club.name)}")
    refute html =~ "alpha"

    # shared sandbox: the LiveView's re-query sees games written here
    record_game(club, ~U[2027-04-01 19:00:00Z])
    Phoenix.PubSub.broadcast(Rinshan.PubSub, "sheets:imported", ImportWorker)

    assert render(view) =~ "alpha"
  end

  defp record_tagged_game(leaderboard, played_at, prefix) do
    {:ok, game} =
      Records.record_game(leaderboard, %{
        played_at: played_at,
        rounds: 2,
        scores: [
          score("#{prefix}-alpha", 1, :east, 40_000),
          score("#{prefix}-beta", 2, :south, 30_000),
          score("#{prefix}-gamma", 3, :west, 22_000),
          score("#{prefix}-delta", 4, :north, 18_000)
        ]
      })

    game
  end
end
