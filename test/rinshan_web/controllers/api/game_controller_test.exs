defmodule RinshanWeb.API.GameControllerTest do
  use RinshanWeb.ConnCase, async: true

  import Rinshan.RecordsFixtures

  alias Rinshan.Records

  defp token, do: Application.get_env(:rinshan, :api_auth)[:token]

  defp authed_conn(conn) do
    conn
    |> put_req_header("authorization", "Bearer #{token()}")
    |> put_req_header("accept", "application/json")
  end

  defp valid_payload(overrides \\ %{}) do
    Map.merge(
      %{
        "played_at" => "2026-05-01T18:00:00Z",
        "rounds" => 2,
        "leftover_points" => 0,
        "scores" => [
          %{
            "seat" => "east",
            "points" => 36_000,
            "rank" => 1,
            "uma" => 30,
            "plus_minus_tenths" => 210,
            "player" => %{
              "discord_uid" => "123456789012345678",
              "discord_id" => "east_tag",
              "name" => "East Player"
            }
          },
          %{
            "seat" => "south",
            "points" => 24_000,
            "rank" => 2,
            "uma" => 10,
            "plus_minus_tenths" => 40,
            "player" => %{"discord_id" => "south_tag"}
          },
          %{
            "seat" => "west",
            "points" => 22_000,
            "rank" => 3,
            "uma" => -10,
            "plus_minus_tenths" => -30,
            "player" => %{"discord_uid" => "222222222222222222"}
          },
          %{
            "seat" => "north",
            "points" => 18_000,
            "rank" => 4,
            "uma" => -30,
            "plus_minus_tenths" => -220,
            "player" => %{"discord_id" => "north_tag", "discord_uid" => "333333333333333333"}
          }
        ]
      },
      overrides
    )
  end

  describe "POST /api/leaderboards/:leaderboard_slug/games" do
    test "creates a game with scores on the leaderboard by slug", %{conn: conn} do
      leaderboard = leaderboard_fixture(%{name: "Club 2026"})

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{"game" => valid_payload()})

      assert %{"data" => data} = json_response(conn, 201)
      assert data["leaderboard_id"] == leaderboard.id
      assert data["player_count"] == 4
      assert data["rounds"] == 2
      assert length(data["scores"]) == 4

      assert [game] = Records.get_leaderboard_games(leaderboard)
      assert game.id == data["id"]

      players = Enum.map(game.scores, & &1.player)
      assert length(players) == 4
      assert Enum.any?(players, &(&1.discord_uid == 123_456_789_012_345_678))
    end

    test "reuses an existing player matched by discord_uid without backfilling", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      existing =
        player_fixture(%{
          name: "Existing",
          discord_id: "keep_me",
          discord_uid: 123_456_789_012_345_678
        })

      [east | rest] = valid_payload()["scores"]

      payload =
        valid_payload(%{
          "scores" => [
            %{
              east
              | "player" => %{
                  "discord_uid" => "123456789012345678",
                  "discord_id" => "should_not_overwrite",
                  "name" => "Should Not Overwrite"
                }
            }
            | rest
          ]
        })

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{"game" => payload})

      assert %{"data" => data} = json_response(conn, 201)
      east_score = Enum.find(data["scores"], &(&1["seat"] == "east"))
      assert east_score["player_id"] == existing.id

      updated = Records.get_player!(existing.id)
      assert updated.name == "Existing"
      assert updated.discord_id == "keep_me"
    end

    test "returns 401 without an authorization header", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      conn =
        conn
        |> put_req_header("accept", "application/json")
        |> post(~p"/api/leaderboards/club-2026/games", valid_payload())

      assert json_response(conn, 401)
      assert Records.list_games() == []
    end

    test "returns 401 with an invalid token", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      conn =
        conn
        |> put_req_header("authorization", "Bearer wrong-token")
        |> post(~p"/api/leaderboards/club-2026/games", valid_payload())

      assert json_response(conn, 401)
      assert Records.list_games() == []
    end

    test "returns 404 for an unknown leaderboard slug", %{conn: conn} do
      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/unknown-leaderboard/games", %{"game" => valid_payload()})

      assert %{"errors" => %{"detail" => _}} = json_response(conn, 404)
      assert Records.list_games() == []
    end

    test "returns 422 when game attributes are invalid", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      payload = valid_payload(%{"rounds" => nil, "played_at" => "not-a-date"})

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{"game" => payload})

      assert %{"errors" => errors} = json_response(conn, 422)
      assert Map.has_key?(errors, "rounds")
      assert Map.has_key?(errors, "played_at")
      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "returns 422 when a score player lacks discord identifiers", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      payload =
        valid_payload(%{
          "scores" => [
            %{
              "seat" => "east",
              "points" => 25_000,
              "plus_minus_tenths" => 0,
              "player" => %{}
            }
          ]
        })

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{"game" => payload})

      assert %{"errors" => errors} = json_response(conn, 422)
      assert Map.has_key?(errors, "discord_uid")
      assert Records.list_games() == []
    end

    test "returns 422 when plus_minus_tenths is missing or null and persists nothing", %{
      conn: conn
    } do
      leaderboard_fixture(%{name: "Club 2026"})

      for bad_value <- [:missing, nil] do
        payload = valid_payload()
        [east | rest] = payload["scores"]

        east =
          case bad_value do
            :missing -> Map.delete(east, "plus_minus_tenths")
            nil -> Map.put(east, "plus_minus_tenths", nil)
          end

        conn =
          conn
          |> authed_conn()
          |> post(~p"/api/leaderboards/club-2026/games", %{
            "game" => %{payload | "scores" => [east | rest]}
          })

        assert %{"errors" => %{"scores" => score_errors}} = json_response(conn, 422)
        assert [%{"plus_minus_tenths" => ["can't be blank"]} | _] = score_errors
      end

      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "returns 422 when rounds is not 1 or 2 and persists nothing", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{
          "game" => valid_payload(%{"rounds" => 8})
        })

      assert %{"errors" => %{"rounds" => ["must be 1 (East-only) or 2 (East-South)"]}} =
               json_response(conn, 422)

      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "returns 422 when player_count does not match number of scores", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{
          "game" => valid_payload(%{"player_count" => 3})
        })

      assert %{"errors" => %{"player_count" => ["must match the number of scores"]}} =
               json_response(conn, 422)

      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "returns 422 when player_count is not 3 or 4", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{
          "game" => valid_payload(%{"player_count" => 5})
        })

      assert %{"errors" => %{"player_count" => ["must be 3 (sanma) or 4 (yonma)"]}} =
               json_response(conn, 422)

      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "returns 422 and rolls back when scores contain duplicate players", %{conn: conn} do
      leaderboard_fixture(%{name: "Club 2026"})

      payload =
        valid_payload(%{
          "scores" => [
            %{
              "seat" => "east",
              "points" => 30_000,
              "plus_minus_tenths" => 50,
              "player" => %{"discord_uid" => "123456789012345678", "discord_id" => "first_tag"}
            },
            %{
              "seat" => "south",
              "points" => 25_000,
              "plus_minus_tenths" => 0,
              "player" => %{"discord_uid" => "123456789012345678"}
            },
            %{
              "seat" => "west",
              "points" => 25_000,
              "plus_minus_tenths" => 0,
              "player" => %{"discord_id" => "unique_tag_w"}
            },
            %{
              "seat" => "north",
              "points" => 20_000,
              "plus_minus_tenths" => -50,
              "player" => %{"discord_id" => "unique_tag_n"}
            }
          ]
        })

      conn =
        conn
        |> authed_conn()
        |> post(~p"/api/leaderboards/club-2026/games", %{"game" => payload})

      assert %{"errors" => %{"scores" => score_errors}} = json_response(conn, 422)
      assert Enum.count(score_errors, &Map.has_key?(&1, "player_id")) == 2
      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "returns 422 with a useful message for invalid seat enum values and persists nothing", %{
      conn: conn
    } do
      leaderboard_fixture(%{name: "Club 2026"})

      for bad_seat <- ["invalid_seat", "EAST", 123, true, %{"x" => 1}, ["east"]] do
        payload = valid_payload()
        [east | rest] = payload["scores"]
        payload = %{payload | "scores" => [%{east | "seat" => bad_seat} | rest]}

        conn =
          conn
          |> authed_conn()
          |> post(~p"/api/leaderboards/club-2026/games", %{"game" => payload})

        assert %{"errors" => %{"scores" => score_errors}} = json_response(conn, 422)
        assert [%{"seat" => ["must be one of: east, north, south, west"]}, _, _, _] = score_errors
      end

      assert Records.list_games() == []
      assert Records.list_players() == []
    end
  end
end
