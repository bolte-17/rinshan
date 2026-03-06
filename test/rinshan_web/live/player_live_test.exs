defmodule RinshanWeb.PlayerLiveTest do
  use RinshanWeb.ConnCase

  import Phoenix.LiveViewTest
  import Rinshan.RecordsFixtures

  @create_attrs %{name: "some name", discord_id: "some discord_id", discord_uid: 42, paid_through: "2026-03-05"}
  @update_attrs %{name: "some updated name", discord_id: "some updated discord_id", discord_uid: 43, paid_through: "2026-03-06"}
  @invalid_attrs %{name: nil, discord_id: nil, discord_uid: nil, paid_through: nil}
  defp create_player(_) do
    player = player_fixture()

    %{player: player}
  end

  describe "Index" do
    setup [:create_player]

    test "lists all players", %{conn: conn, player: player} do
      {:ok, _index_live, html} = live(conn, ~p"/players")

      assert html =~ "Listing Players"
      assert html =~ player.name
    end

    test "saves new player", %{conn: conn} do
      {:ok, index_live, _html} = live(conn, ~p"/players")

      assert {:ok, form_live, _} =
               index_live
               |> element("a", "New Player")
               |> render_click()
               |> follow_redirect(conn, ~p"/players/new")

      assert render(form_live) =~ "New Player"

      assert form_live
             |> form("#player-form", player: @invalid_attrs)
             |> render_change() =~ "can&#39;t be blank"

      assert {:ok, index_live, _html} =
               form_live
               |> form("#player-form", player: @create_attrs)
               |> render_submit()
               |> follow_redirect(conn, ~p"/players")

      html = render(index_live)
      assert html =~ "Player created successfully"
      assert html =~ "some name"
    end

    test "updates player in listing", %{conn: conn, player: player} do
      {:ok, index_live, _html} = live(conn, ~p"/players")

      assert {:ok, form_live, _html} =
               index_live
               |> element("#players-#{player.id} a", "Edit")
               |> render_click()
               |> follow_redirect(conn, ~p"/players/#{player}/edit")

      assert render(form_live) =~ "Edit Player"

      assert form_live
             |> form("#player-form", player: @invalid_attrs)
             |> render_change() =~ "can&#39;t be blank"

      assert {:ok, index_live, _html} =
               form_live
               |> form("#player-form", player: @update_attrs)
               |> render_submit()
               |> follow_redirect(conn, ~p"/players")

      html = render(index_live)
      assert html =~ "Player updated successfully"
      assert html =~ "some updated name"
    end

    test "deletes player in listing", %{conn: conn, player: player} do
      {:ok, index_live, _html} = live(conn, ~p"/players")

      assert index_live |> element("#players-#{player.id} a", "Delete") |> render_click()
      refute has_element?(index_live, "#players-#{player.id}")
    end
  end

  describe "Show" do
    setup [:create_player]

    test "displays player", %{conn: conn, player: player} do
      {:ok, _show_live, html} = live(conn, ~p"/players/#{player}")

      assert html =~ "Show Player"
      assert html =~ player.name
    end

    test "updates player and returns to show", %{conn: conn, player: player} do
      {:ok, show_live, _html} = live(conn, ~p"/players/#{player}")

      assert {:ok, form_live, _} =
               show_live
               |> element("a", "Edit")
               |> render_click()
               |> follow_redirect(conn, ~p"/players/#{player}/edit?return_to=show")

      assert render(form_live) =~ "Edit Player"

      assert form_live
             |> form("#player-form", player: @invalid_attrs)
             |> render_change() =~ "can&#39;t be blank"

      assert {:ok, show_live, _html} =
               form_live
               |> form("#player-form", player: @update_attrs)
               |> render_submit()
               |> follow_redirect(conn, ~p"/players/#{player}")

      html = render(show_live)
      assert html =~ "Player updated successfully"
      assert html =~ "some updated name"
    end
  end
end
