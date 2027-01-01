defmodule RinshanWeb.AuthControllerTest do
  # Not async: this file rewrites the `:rinshan, :discord_oauth` application
  # environment (stubbed adapters, and one test clears `client_id` to cover the
  # unconfigured path). ExUnit finishes every async case before the first sync
  # one, so keeping it synchronous means `Rinshan.Discord.configured?/0` cannot
  # flicker underneath the navbar's sign-in gate in RinshanWeb.NavsTest.
  use RinshanWeb.ConnCase, async: false

  import Phoenix.LiveViewTest, only: [live: 2, has_element?: 2, has_element?: 3]

  alias Rinshan.Discord
  alias Rinshan.Records
  alias Rinshan.RecordsFixtures

  @uid "87423912754213"
  @username "alice"

  defmodule StubAdapter do
    @moduledoc "Req adapter serving canned responses from the process dictionary."

    def run(%Req.Request{url: %URI{path: path}} = request) do
      canned = Process.get({:discord_stub, path})
      {request, Req.Response.new(status: 200, body: canned)}
    end
  end

  defp stub_discord(username \\ @username, uid \\ @uid) do
    original = Application.get_env(:rinshan, :discord_oauth, [])

    Process.put({:discord_stub, "/api/v10/oauth2/token"}, %{"access_token" => "stubbed-token"})

    Process.put({:discord_stub, "/api/v10/users/@me"}, %{
      "id" => uid,
      "username" => username,
      "global_name" => "Alice"
    })

    Application.put_env(
      :rinshan,
      :discord_oauth,
      Keyword.put(original, :req_opts, adapter: StubAdapter)
    )

    on_exit(fn -> Application.put_env(:rinshan, :discord_oauth, original) end)
  end

  defp start_flow(conn) do
    conn = get(conn, ~p"/auth/discord/new")
    location = hd(get_resp_header(conn, "location"))
    query = location |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    assert query["state"] =~ ~r/^[A-Za-z0-9_-]{20,}$/
    {conn, query}
  end

  defp redirecting_to_home?(conn) do
    conn.status == 302 and hd(get_resp_header(conn, "location")) == "/"
  end

  defp home_body(conn) do
    conn |> get(~p"/") |> html_response(200)
  end

  describe "GET /auth/discord/new" do
    test "redirects to the authorize endpoint with a state nonce" do
      conn = get(build_conn(), ~p"/auth/discord/new")
      location = hd(get_resp_header(conn, "location"))
      query = location |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()

      assert String.starts_with?(location, "https://discord.com/oauth2/authorize?")
      assert query["client_id"] == "test-client-id"
      assert query["response_type"] == "code"
      assert query["scope"] == "identify"
      assert query["redirect_uri"] == Discord.redirect_uri()
      assert query["state"] =~ ~r/^[A-Za-z0-9_-]{20,}$/
    end

    test "refuses when credentials are not configured" do
      original = Application.get_env(:rinshan, :discord_oauth, [])
      Application.put_env(:rinshan, :discord_oauth, Keyword.put(original, :client_id, nil))
      on_exit(fn -> Application.put_env(:rinshan, :discord_oauth, original) end)

      conn = get(build_conn(), ~p"/auth/discord/new")
      assert redirecting_to_home?(conn)
    end
  end

  describe "GET /auth/discord/callback" do
    test "logs in a player already pinned by discord_uid", %{conn: conn} do
      RecordsFixtures.player_fixture(%{
        name: "Alice A.",
        discord_uid: String.to_integer(@uid),
        discord_id: "alice"
      })

      stub_discord()
      {conn, query} = start_flow(conn)
      conn = get(conn, ~p"/auth/discord/callback", %{"code" => "c", "state" => query["state"]})
      assert redirecting_to_home?(conn)

      body = home_body(conn)
      assert body =~ "Signed in as Alice A."
      assert body =~ "Sign out"
      refute body =~ "Sign in</a>", "sign-in affordance should be gone"
    end

    test "falls back to the registry handle and backfills the uid", %{conn: conn} do
      player =
        RecordsFixtures.player_fixture(%{discord_uid: nil, discord_id: @username, name: "Alice"})

      stub_discord()
      {conn, query} = start_flow(conn)
      conn = get(conn, ~p"/auth/discord/callback", %{"code" => "c", "state" => query["state"]})
      assert redirecting_to_home?(conn)

      assert Records.get_player!(player.id).discord_uid == String.to_integer(@uid)
    end

    test "rejects unknown Discord accounts without creating players", %{conn: conn} do
      stub_discord("stranger", "999999999999999999")
      {conn, query} = start_flow(conn)
      conn = get(conn, ~p"/auth/discord/callback", %{"code" => "c", "state" => query["state"]})
      assert redirecting_to_home?(conn)

      assert home_body(conn) =~ "No player in the records matches that Discord account"
      assert Records.list_players() == []
    end

    test "refuses a mismatched state and consumes the nonce", %{conn: conn} do
      RecordsFixtures.player_fixture(%{discord_uid: String.to_integer(@uid), discord_id: "alice"})

      stub_discord()
      {conn, query} = start_flow(conn)
      conn = get(conn, ~p"/auth/discord/callback", %{"code" => "c", "state" => "forged"})
      assert redirecting_to_home?(conn)

      # the genuine state is burned by the failed attempt (replay protection)
      conn = get(conn, ~p"/auth/discord/callback", %{"code" => "c", "state" => query["state"]})
      assert redirecting_to_home?(conn)
      assert home_body(conn) =~ "invalid or expired"
    end

    test "handles a canceled consent screen", %{conn: conn} do
      conn = get(conn, "/auth/discord/callback?error=access_denied&state=x")
      assert redirecting_to_home?(conn)
      assert home_body(conn) =~ "cancelled"
    end
  end

  describe "DELETE /auth/discord/delete" do
    test "drops the session", %{conn: conn} do
      RecordsFixtures.player_fixture(%{discord_uid: String.to_integer(@uid), discord_id: "alice"})

      stub_discord()
      {conn, query} = start_flow(conn)
      conn = get(conn, ~p"/auth/discord/callback", %{"code" => "c", "state" => query["state"]})

      conn = delete(conn, ~p"/auth/discord/delete")
      assert redirecting_to_home?(conn)

      body = home_body(conn)
      assert body =~ "Sign in"
      refute body =~ "Sign out"
    end
  end

  test "signed-in state reaches LiveViews through on_mount", %{conn: conn} do
    player =
      RecordsFixtures.player_fixture(%{
        name: "Alice",
        discord_uid: String.to_integer(@uid),
        discord_id: "alice"
      })

    stub_discord()
    {conn, query} = start_flow(conn)
    conn = get(conn, ~p"/auth/discord/callback", %{"code" => "c", "state" => query["state"]})

    {:ok, view, _html} = live(conn, ~p"/players/#{player.id}")
    assert has_element?(view, "#account-menu a[href='/auth/discord/delete']", "Sign out")
    assert has_element?(view, "#account-menu a[href='/players/#{player.id}']", "Alice")
  end
end
