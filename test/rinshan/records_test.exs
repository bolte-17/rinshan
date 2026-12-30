defmodule Rinshan.RecordsTest do
  use Rinshan.DataCase

  alias Rinshan.Records

  describe "games" do
    alias Rinshan.Records.Game

    import Rinshan.RecordsFixtures

    @invalid_attrs %{player_count: nil, rounds: nil, leftover_points: nil, played_at: nil}

    test "list_games/0 returns all games" do
      game =
        game_fixture()
        |> Rinshan.Repo.preload(leaderboard: [], scores: [:player])

      assert Records.list_games() == [game]
    end

    test "get_game!/1 returns the game with given id" do
      game = game_fixture()
      assert Records.get_game!(game.id) == game
    end

    test "create_game/1 with valid data creates a game" do
      valid_attrs = %{
        player_count: 42,
        rounds: 42,
        leftover_points: 42,
        played_at: ~U[2026-03-05 04:15:00Z]
      }

      assert {:ok, %Game{} = game} = Records.create_game(valid_attrs)
      assert game.player_count == 42
      assert game.rounds == 42
      assert game.leftover_points == 42
      assert game.played_at == ~U[2026-03-05 04:15:00Z]
    end

    test "create_game/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Records.create_game(@invalid_attrs)
    end

    test "update_game/2 with valid data updates the game" do
      game = game_fixture()

      update_attrs = %{
        player_count: 43,
        rounds: 43,
        leftover_points: 43,
        played_at: ~U[2026-03-06 04:15:00Z]
      }

      assert {:ok, %Game{} = game} = Records.update_game(game, update_attrs)
      assert game.player_count == 43
      assert game.rounds == 43
      assert game.leftover_points == 43
      assert game.played_at == ~U[2026-03-06 04:15:00Z]
    end

    test "update_game/2 with invalid data returns error changeset" do
      game = game_fixture()
      assert {:error, %Ecto.Changeset{}} = Records.update_game(game, @invalid_attrs)
      assert game == Records.get_game!(game.id)
    end

    test "delete_game/1 deletes the game" do
      game = game_fixture()
      assert {:ok, %Game{}} = Records.delete_game(game)
      assert_raise Ecto.NoResultsError, fn -> Records.get_game!(game.id) end
    end

    test "change_game/1 returns a game changeset" do
      game = game_fixture()
      assert %Ecto.Changeset{} = Records.change_game(game)
    end
  end

  describe "players" do
    alias Rinshan.Records.Player

    import Rinshan.RecordsFixtures

    @invalid_attrs %{name: nil, discord_id: nil, discord_uid: nil, paid_through: nil}

    test "list_players/0 returns all players" do
      player = player_fixture()
      assert Records.list_players() == [player]
    end

    test "get_player!/1 returns the player with given id" do
      player = player_fixture()
      assert Records.get_player!(player.id) == player
    end

    test "create_player/1 with valid data creates a player" do
      valid_attrs = %{
        name: "some name",
        discord_id: "some discord_id",
        discord_uid: 42,
        paid_through: ~D[2026-03-05]
      }

      assert {:ok, %Player{} = player} = Records.create_player(valid_attrs)
      assert player.name == "some name"
      assert player.discord_id == "some discord_id"
      assert player.discord_uid == 42
      assert player.paid_through == ~D[2026-03-05]
    end

    test "create_player/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Records.create_player(@invalid_attrs)
    end

    test "update_player/2 with valid data updates the player" do
      player = player_fixture()

      update_attrs = %{
        name: "some updated name",
        discord_id: "some updated discord_id",
        discord_uid: 43,
        paid_through: ~D[2026-03-06]
      }

      assert {:ok, %Player{} = player} = Records.update_player(player, update_attrs)
      assert player.name == "some updated name"
      assert player.discord_id == "some updated discord_id"
      assert player.discord_uid == 43
      assert player.paid_through == ~D[2026-03-06]
    end

    test "update_player/2 with invalid data returns error changeset" do
      player = player_fixture()
      assert {:error, %Ecto.Changeset{}} = Records.update_player(player, @invalid_attrs)
      assert player == Records.get_player!(player.id)
    end

    test "delete_player/1 deletes the player" do
      player = player_fixture()
      assert {:ok, %Player{}} = Records.delete_player(player)
      assert_raise Ecto.NoResultsError, fn -> Records.get_player!(player.id) end
    end

    test "change_player/1 returns a player changeset" do
      player = player_fixture()
      assert %Ecto.Changeset{} = Records.change_player(player)
    end
  end

  describe "leaderboards" do
    alias Rinshan.Records.Leaderboard

    import Rinshan.RecordsFixtures

    @invalid_attrs %{name: nil, sheets_id: nil, ruleset_id: nil}

    test "list_leaderboards/0 returns all leaderboards" do
      leaderboard = leaderboard_fixture()
      assert Records.list_leaderboards() == [leaderboard]
    end

    test "get_leaderboard!/1 returns the leaderboard with given id" do
      leaderboard = leaderboard_fixture()
      assert Records.get_leaderboard!(leaderboard.id) == leaderboard
    end

    test "create_leaderboard/1 with valid data creates a leaderboard" do
      ruleset = ruleset_fixture()
      valid_attrs = %{name: "some name", sheets_id: "some sheets_id", ruleset_id: ruleset.id}

      assert {:ok, %Leaderboard{} = leaderboard} = Records.create_leaderboard(valid_attrs)
      leaderboard = Rinshan.Repo.preload(leaderboard, :ruleset)
      assert leaderboard.name == "some name"
      assert leaderboard.sheets_id == "some sheets_id"
      assert leaderboard.ruleset_id == ruleset.id
      assert leaderboard.ruleset.id == ruleset.id
    end

    test "create_leaderboard/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Records.create_leaderboard(@invalid_attrs)
    end

    test "update_leaderboard/2 with valid data updates the leaderboard" do
      leaderboard = leaderboard_fixture()
      new_ruleset = ruleset_fixture()

      update_attrs = %{
        name: "some updated name",
        sheets_id: "some updated sheets_id",
        ruleset_id: new_ruleset.id
      }

      assert {:ok, %Leaderboard{} = leaderboard} =
               Records.update_leaderboard(leaderboard, update_attrs)

      leaderboard = Rinshan.Repo.preload(leaderboard, :ruleset)
      assert leaderboard.name == "some updated name"
      assert leaderboard.sheets_id == "some updated sheets_id"
      assert leaderboard.ruleset_id == new_ruleset.id
    end

    test "update_leaderboard/2 with invalid data returns error changeset" do
      leaderboard = leaderboard_fixture()
      assert {:error, %Ecto.Changeset{}} = Records.update_leaderboard(leaderboard, @invalid_attrs)
      assert leaderboard == Records.get_leaderboard!(leaderboard.id)
    end

    test "delete_leaderboard/1 deletes the leaderboard" do
      leaderboard = leaderboard_fixture()
      assert {:ok, %Leaderboard{}} = Records.delete_leaderboard(leaderboard)
      assert_raise Ecto.NoResultsError, fn -> Records.get_leaderboard!(leaderboard.id) end
    end

    test "change_leaderboard/1 returns a leaderboard changeset" do
      leaderboard = leaderboard_fixture()
      assert %Ecto.Changeset{} = Records.change_leaderboard(leaderboard)
    end
  end
end
