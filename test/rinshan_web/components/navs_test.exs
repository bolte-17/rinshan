defmodule RinshanWeb.NavsTest do
  use RinshanWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Rinshan.RecordsFixtures

  setup do
    leaderboard_fixture(%{name: "Club Nav Test", year: 2027})
    :ok
  end

  test "page links stay unbroken and logged-in account actions move to a right-hand icon dropdown",
       %{conn: conn} do
    player = player_fixture(%{name: "Nathan F."})

    {:ok, view, _html} =
      conn
      |> log_in_user(player)
      |> live(~p"/leaderboards")

    # Page navigation keeps white-space: nowrap on the <ul> (inherited by every
    # link) while the logo side and link row split available width cleanly.
    assert has_element?(view, "ul#nav-links-menu.whitespace-nowrap.flex-nowrap")
    assert has_element?(view, "ul#nav-links-full.whitespace-nowrap")
    assert has_element?(view, ".navbar > .navbar-start.w-auto.shrink-0")
    assert has_element?(view, ".navbar > div.navbar-end.lg\\:w-auto.lg\\:flex-1")
    assert has_element?(view, "#nav-links-menu a", "Join Us")

    # Account controls live outside both page-link lists, as a direct child of
    # the navbar so they also render on mobile (where navbar-end is hidden).
    assert has_element?(view, ".navbar > #navbar-account.dropdown.dropdown-end")
    refute has_element?(view, "#nav-links-menu a[href='/players/#{player.id}']")
    refute has_element?(view, "#nav-links-full a[href='/players/#{player.id}']")
    refute has_element?(view, "#nav-links-menu a[href='/auth/discord/delete']")
    refute has_element?(view, "#nav-links-full a[href='/auth/discord/delete']")

    assert has_element?(view, "#account-menu-trigger[aria-label='Account menu'].btn-ghost")
    refute has_element?(view, "#account-menu-trigger.btn-circle")
    assert has_element?(view, "#account-menu-trigger span.hero-user-circle-solid")

    # Custom compact panel (not daisyUI .menu, so no black/neutral active pill):
    # overlaps the navbar slightly, hugs trigger width, and left-aligns labels
    # in the app's brand red link style.
    assert has_element?(view, "#account-menu.dropdown-content.-mt-1\\.5.w-max.shadow-lg")
    refute has_element?(view, "#account-menu.menu")

    assert has_element?(
             view,
             "#account-menu a.link-hover.text-primary.text-left",
             "Nathan F."
           )

    assert has_element?(
             view,
             "#account-menu a.link-hover.text-primary.text-left",
             "Sign out"
           )

    # Player's name is itself the profile link, so name and destination aren't duplicated.
    assert has_element?(view, "#account-menu a[href='/players/#{player.id}']", "Nathan F.")
    refute has_element?(view, "#account-menu .menu-title")
    refute has_element?(view, "#account-menu a", "My Profile")

    assert has_element?(
             view,
             "#account-menu a[href='/auth/discord/delete'][data-method='delete']",
             "Sign out"
           )

    refute has_element?(view, "#navbar-sign-in")
  end

  test "signed-out navbar shows a compact Sign in with Discord control outside the page links",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/leaderboards")

    assert has_element?(view, ".navbar > #navbar-account #navbar-sign-in")
    assert has_element?(view, "#navbar-sign-in[href='/auth/discord/new']", "Sign in")
    assert has_element?(view, "#navbar-sign-in .fa-discord")
    refute has_element?(view, "#account-menu")
    refute has_element?(view, "#nav-links-menu a[href='/auth/discord/new']")
    refute has_element?(view, "#nav-links-full a[href='/auth/discord/new']")
    assert has_element?(view, "#nav-links-menu a", "Join Us")
  end

  defp log_in_user(conn, player) do
    init_test_session(conn, %{"player_id" => player.id})
  end
end
