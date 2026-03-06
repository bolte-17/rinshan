defmodule RinshanWeb.PageControllerTest do
  use RinshanWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Discover the exciting world of Japanese Mahjong!"
  end
end
