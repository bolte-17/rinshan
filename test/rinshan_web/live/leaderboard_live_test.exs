defmodule RinshanWeb.LeaderboardLiveTest do
  use RinshanWeb.ConnCase

  import Phoenix.LiveViewTest
  import Rinshan.RecordsFixtures

  @create_attrs %{name: "some name", sheets_id: "some sheets_id", ruleset: "qcr_2026"}
  @update_attrs %{
    name: "some updated name",
    sheets_id: "some updated sheets_id",
    ruleset: "qcr_2025"
  }
  @invalid_attrs %{name: nil, sheets_id: nil, ruleset: "qcr_2025"}
  defp create_leaderboard(_) do
    leaderboard = leaderboard_fixture()

    %{leaderboard: leaderboard}
  end

  describe "Index" do
    setup [:create_leaderboard]

    test "lists all leaderboards", %{conn: conn, leaderboard: leaderboard} do
      {:ok, _index_live, html} = live(conn, ~p"/leaderboards")

      assert html =~ "Listing Leaderboards"
      assert html =~ leaderboard.name
    end

    test "saves new leaderboard", %{conn: conn} do
      {:ok, index_live, _html} = live(conn, ~p"/leaderboards")

      assert {:ok, form_live, _} =
               index_live
               |> element("a", "New Leaderboard")
               |> render_click()
               |> follow_redirect(conn, ~p"/leaderboards/new")

      assert render(form_live) =~ "New Leaderboard"

      assert form_live
             |> form("#leaderboard-form", leaderboard: @invalid_attrs)
             |> render_change() =~ "can&#39;t be blank"

      assert {:ok, index_live, _html} =
               form_live
               |> form("#leaderboard-form", leaderboard: @create_attrs)
               |> render_submit()
               |> follow_redirect(conn, ~p"/leaderboards")

      html = render(index_live)
      assert html =~ "Leaderboard created successfully"
      assert html =~ "some name"
    end

    test "updates leaderboard in listing", %{conn: conn, leaderboard: leaderboard} do
      {:ok, index_live, _html} = live(conn, ~p"/leaderboards")

      assert {:ok, form_live, _html} =
               index_live
               |> element("#leaderboards-#{leaderboard.id} a", "Edit")
               |> render_click()
               |> follow_redirect(conn, ~p"/leaderboards/#{leaderboard}/edit")

      assert render(form_live) =~ "Edit Leaderboard"

      assert form_live
             |> form("#leaderboard-form", leaderboard: @invalid_attrs)
             |> render_change() =~ "can&#39;t be blank"

      assert {:ok, index_live, _html} =
               form_live
               |> form("#leaderboard-form", leaderboard: @update_attrs)
               |> render_submit()
               |> follow_redirect(conn, ~p"/leaderboards")

      html = render(index_live)
      assert html =~ "Leaderboard updated successfully"
      assert html =~ "some updated name"
    end

    test "deletes leaderboard in listing", %{conn: conn, leaderboard: leaderboard} do
      {:ok, index_live, _html} = live(conn, ~p"/leaderboards")

      assert index_live
             |> element("#leaderboards-#{leaderboard.id} a", "Delete")
             |> render_click()

      refute has_element?(index_live, "#leaderboards-#{leaderboard.id}")
    end
  end

  describe "Show" do
    setup [:create_leaderboard]

    test "displays leaderboard", %{conn: conn, leaderboard: leaderboard} do
      {:ok, _show_live, html} = live(conn, ~p"/leaderboards/#{leaderboard}")

      assert html =~ "Show Leaderboard"
      assert html =~ leaderboard.name
    end

    test "updates leaderboard and returns to show", %{conn: conn, leaderboard: leaderboard} do
      {:ok, show_live, _html} = live(conn, ~p"/leaderboards/#{leaderboard}")

      assert {:ok, form_live, _} =
               show_live
               |> element("a", "Edit")
               |> render_click()
               |> follow_redirect(conn, ~p"/leaderboards/#{leaderboard}/edit?return_to=show")

      assert render(form_live) =~ "Edit Leaderboard"

      assert form_live
             |> form("#leaderboard-form", leaderboard: @invalid_attrs)
             |> render_change() =~ "can&#39;t be blank"

      assert {:ok, show_live, _html} =
               form_live
               |> form("#leaderboard-form", leaderboard: @update_attrs)
               |> render_submit()
               |> follow_redirect(conn, ~p"/leaderboards/#{leaderboard}")

      html = render(show_live)
      assert html =~ "Leaderboard updated successfully"
      assert html =~ "some updated name"
    end
  end
end
