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
        player_count: 4,
        rounds: 2,
        leftover_points: 42,
        played_at: ~U[2026-03-05 04:15:00Z]
      }

      assert {:ok, %Game{} = game} = Records.create_game(valid_attrs)
      assert game.player_count == 4
      assert game.rounds == 2
      assert game.leftover_points == 42
      assert game.played_at == ~U[2026-03-05 04:15:00Z]
    end

    test "create_game/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Records.create_game(@invalid_attrs)
    end

    test "changeset validates rounds and player_count inclusion" do
      base_attrs = %{
        player_count: 4,
        rounds: 2,
        leftover_points: 0,
        played_at: ~U[2026-03-05 04:15:00Z]
      }

      for bad_rounds <- [0, 3, 8] do
        assert {:error, changeset} = Records.create_game(%{base_attrs | rounds: bad_rounds})

        assert %{rounds: ["must be 1 (East-only) or 2 (East-South)"]} =
                 errors_on(changeset)
      end

      for bad_count <- [1, 2, 5] do
        assert {:error, changeset} = Records.create_game(%{base_attrs | player_count: bad_count})

        assert %{player_count: ["must be 3 (sanma) or 4 (yonma)"]} =
                 errors_on(changeset)
      end
    end

    test "changeset validates player_count matches score count when scores are cast" do
      scores =
        for i <- 1..3 do
          %{
            seat: "east",
            points: 25_000,
            penalty: 0,
            plus_minus_tenths: 0,
            player_id: i
          }
        end

      assert {:error, changeset} =
               Records.create_game(%{
                 player_count: 4,
                 rounds: 2,
                 leftover_points: 0,
                 played_at: ~U[2026-03-05 04:15:00Z],
                 scores: scores
               })

      assert %{player_count: ["must match the number of scores"]} = errors_on(changeset)
    end

    test "changeset rejects duplicate players in scores on create" do
      player_ids = [101, 101, 102, 103]

      scores =
        Enum.map(player_ids, fn player_id ->
          %{
            seat: "east",
            points: 25_000,
            penalty: 0,
            plus_minus_tenths: 0,
            player_id: player_id
          }
        end)

      assert {:error, changeset} =
               Records.create_game(%{
                 player_count: 4,
                 rounds: 2,
                 leftover_points: 0,
                 played_at: ~U[2026-03-05 04:15:00Z],
                 scores: scores
               })

      assert %{scores: score_errors} = errors_on(changeset)
      assert Enum.count(score_errors, &(&1[:player_id] == ["is duplicated in this game"])) == 2
      assert Enum.count(score_errors, &(&1 == %{})) == 2
    end

    test "update_game/2 rejects duplicate players even when player_id is unchanged" do
      players =
        for i <- 1..4 do
          player_fixture(%{discord_id: "dup_update_#{i}", discord_uid: nil})
        end

      {:ok, game} =
        Records.create_game(%{
          player_count: 4,
          rounds: 2,
          leftover_points: 0,
          played_at: ~U[2026-03-05 04:15:00Z],
          scores:
            Enum.map(players, fn player ->
              %{
                points: 25_000,
                penalty: 0,
                plus_minus_tenths: 0,
                player_id: player.id
              }
            end)
        })

      game = Rinshan.Repo.preload(game, :scores)
      [s1, s2, s3, s4] = Enum.sort_by(game.scores, & &1.id)

      score_params = [
        %{id: s1.id, player_id: s2.player_id},
        %{id: s2.id},
        %{id: s3.id},
        %{id: s4.id}
      ]

      assert {:error, changeset} = Records.update_game(game, %{scores: score_params})
      assert %{scores: score_errors} = errors_on(changeset)
      assert Enum.count(score_errors, &(&1[:player_id] == ["is duplicated in this game"])) == 2

      reloaded = Rinshan.Repo.preload(Records.get_game!(game.id), :scores)

      assert reloaded.scores |> Enum.map(& &1.player_id) |> Enum.sort() ==
               players |> Enum.map(& &1.id) |> Enum.sort()
    end

    test "update_game/2 with valid data updates the game" do
      game = game_fixture()

      for i <- 1..3 do
        player = player_fixture(%{discord_id: "upd_tag_#{i}", discord_uid: 10_000 + i})

        Rinshan.Repo.insert!(%Rinshan.Records.Score{
          game_id: game.id,
          player_id: player.id,
          points: 25_000,
          penalty: 0,
          plus_minus_tenths: 0
        })
      end

      game = Rinshan.Repo.preload(game, :scores)
      assert length(game.scores) == 3

      update_attrs = %{
        player_count: 3,
        rounds: 1,
        leftover_points: 43,
        played_at: ~U[2026-03-06 04:15:00Z]
      }

      assert {:ok, %Game{} = game} = Records.update_game(game, update_attrs)
      assert game.player_count == 3
      assert game.rounds == 1
      assert game.leftover_points == 43
      assert game.played_at == ~U[2026-03-06 04:15:00Z]
    end

    test "update_game/2 validates player_count changes against existing scores" do
      leaderboard = leaderboard_fixture()

      {:ok, game} =
        Records.record_game(leaderboard, %{
          played_at: ~U[2026-03-05 04:15:00Z],
          rounds: 2,
          scores:
            for i <- 1..4 do
              %{
                seat: "east",
                points: 25_000,
                penalty: 0,
                plus_minus_tenths: 0,
                player: %{discord_id: "pc_count_tag_#{i}"}
              }
            end
        })

      assert {:error, changeset} = Records.update_game(game, %{player_count: 3})
      assert %{player_count: ["must match the number of scores"]} = errors_on(changeset)
      assert Records.get_game!(game.id).player_count == 4

      preloaded = Rinshan.Repo.preload(game, :scores)

      assert {:error, changeset} = Records.update_game(preloaded, %{player_count: 3})
      assert %{player_count: ["must match the number of scores"]} = errors_on(changeset)

      assert {:ok, %Game{player_count: 4}} =
               Records.update_game(preloaded, %{player_count: 4, rounds: 1})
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

  describe "record_game" do
    import Rinshan.RecordsFixtures

    def game_attrs(scores) do
      %{
        played_at: ~U[2026-04-01 19:00:00Z],
        rounds: 2,
        scores: scores
      }
    end

    def score_attrs(overrides \\ %{}) do
      Map.merge(
        %{seat: "east", points: 25_000, penalty: 0, rank: 1, uma: 15, plus_minus_tenths: 0},
        overrides
      )
    end

    test "creates a game and scores on the leaderboard, creating missing players" do
      leaderboard = leaderboard_fixture(%{name: "Club 2026"})

      attrs =
        game_attrs([
          score_attrs(%{
            seat: "east",
            points: 35_000,
            rank: 1,
            player: %{discord_uid: "123456789012345678", discord_id: "alice_tag", name: "Alice"}
          }),
          score_attrs(%{
            seat: "south",
            points: 25_000,
            rank: 2,
            player: %{discord_id: "bob_tag"}
          }),
          score_attrs(%{
            seat: "west",
            points: 20_000,
            rank: 3,
            player: %{discord_uid: "987654321098765432"}
          }),
          score_attrs(%{
            seat: "north",
            points: 20_000,
            rank: 4,
            player: %{discord_id: "dave_tag", discord_uid: 555_555_555_555_555_555}
          })
        ])

      assert {:ok, game} = Records.record_game(leaderboard, attrs)
      assert game.leaderboard_id == leaderboard.id
      assert game.player_count == 4
      assert game.leftover_points == 0
      assert length(game.scores) == 4

      players = Enum.map(game.scores, & &1.player)
      assert length(Enum.uniq_by(players, & &1.id)) == 4

      bob = Enum.find(players, &(&1.discord_id == "bob_tag"))
      assert bob.name == "bob_tag"
      assert is_nil(bob.discord_uid)

      uid_only = Enum.find(players, &(&1.discord_uid == 987_654_321_098_765_432))
      assert uid_only.name == "discord:987654321098765432"
    end

    test "prefers discord_uid over discord_id and never backfills existing players" do
      leaderboard = leaderboard_fixture()
      by_uid = player_fixture(%{name: "Original", discord_id: "tag_a", discord_uid: 111})
      by_tag = player_fixture(%{name: "Other", discord_id: "tag_b", discord_uid: 222})
      tag_only = player_fixture(%{name: "Tag Only", discord_id: "tag_only", discord_uid: nil})

      attrs =
        game_attrs([
          score_attrs(%{player: %{discord_uid: "111", discord_id: "tag_b", name: "Changed"}}),
          score_attrs(%{player: %{discord_id: "tag_only", discord_uid: "333", name: "Changed"}}),
          score_attrs(%{player: %{discord_id: "other_tag_1"}}),
          score_attrs(%{player: %{discord_id: "other_tag_2"}})
        ])

      assert {:ok, game} = Records.record_game(leaderboard, attrs)
      assert length(game.scores) == 4

      player_ids = Enum.map(game.scores, & &1.player_id)
      assert length(Enum.uniq(player_ids)) == 4
      assert by_uid.id in player_ids
      assert tag_only.id in player_ids
      refute by_tag.id in player_ids

      assert Rinshan.Repo.get!(Rinshan.Records.Player, by_uid.id).name == "Original"
      assert is_nil(Rinshan.Repo.get!(Rinshan.Records.Player, tag_only.id).discord_uid)
    end

    test "falls back to discord_id when uid is not found" do
      leaderboard = leaderboard_fixture()
      existing = player_fixture(%{name: "Existing", discord_id: "fallback_tag", discord_uid: nil})

      attrs =
        game_attrs([
          score_attrs(%{player: %{discord_uid: "999", discord_id: "fallback_tag"}}),
          score_attrs(%{player: %{discord_id: "new_tag"}}),
          score_attrs(%{player: %{discord_id: "tag_c"}}),
          score_attrs(%{player: %{discord_id: "tag_d"}})
        ])

      assert {:ok, game} = Records.record_game(leaderboard, attrs)
      player_ids = game.scores |> Enum.map(& &1.player_id) |> Enum.uniq()
      assert length(player_ids) == 4
      assert existing.id in player_ids
    end

    test "does not fall back to discord_id of a player with a different discord_uid" do
      leaderboard = leaderboard_fixture()
      alice = player_fixture(%{name: "Alice", discord_id: "alice", discord_uid: 111})
      tagged = player_fixture(%{name: "Tagged", discord_id: "taken_tag", discord_uid: 222})

      new_tag_attrs =
        game_attrs([
          score_attrs(%{player: %{discord_uid: "999", discord_id: "brand_new_tag"}}),
          score_attrs(%{player: %{discord_id: "tag_e1"}}),
          score_attrs(%{player: %{discord_id: "tag_e2"}}),
          score_attrs(%{player: %{discord_id: "tag_e3"}})
        ])

      assert {:ok, game} = Records.record_game(leaderboard, new_tag_attrs)
      new_score = Enum.find(game.scores, &(&1.player.discord_uid == 999))
      assert new_score
      refute alice.id in Enum.map(game.scores, & &1.player_id)
      assert new_score.player.discord_id == "brand_new_tag"

      conflicting_tag_attrs =
        game_attrs([
          score_attrs(%{player: %{discord_uid: "1000", discord_id: "taken_tag"}}),
          score_attrs(%{player: %{discord_id: "tag_e4"}}),
          score_attrs(%{player: %{discord_id: "tag_e5"}}),
          score_attrs(%{player: %{discord_id: "tag_e6"}})
        ])

      assert {:error, changeset} = Records.record_game(leaderboard, conflicting_tag_attrs)
      assert %{discord_id: ["has already been taken"]} = errors_on(changeset)
      assert length(Records.list_games()) == 1

      recorded_player_ids =
        Records.list_games() |> Enum.flat_map(& &1.scores) |> Enum.map(& &1.player_id)

      refute tagged.id in recorded_player_ids
    end

    test "rejects scores missing plus_minus_tenths and rolls back players" do
      leaderboard = leaderboard_fixture()

      attrs =
        game_attrs([
          score_attrs(%{player: %{discord_id: "pm_tag_1"}}),
          score_attrs(%{plus_minus_tenths: nil, player: %{discord_id: "pm_tag_2"}}),
          score_attrs(%{player: %{discord_id: "pm_tag_3"}}),
          score_attrs(%{player: %{discord_id: "pm_tag_4"}})
        ])
        |> update_in([:scores], fn [first | rest] ->
          [Map.delete(first, :plus_minus_tenths) | rest]
        end)

      assert {:error, changeset} = Records.record_game(leaderboard, attrs)
      score_errors = Ecto.Changeset.traverse_errors(changeset, fn {m, _} -> m end)[:scores]
      assert %{plus_minus_tenths: ["can't be blank"]} = Enum.at(score_errors, 0)
      assert %{plus_minus_tenths: ["can't be blank"]} = Enum.at(score_errors, 1)
      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "rolls back the game and players when a score is invalid" do
      leaderboard = leaderboard_fixture()

      attrs =
        game_attrs([
          score_attrs(%{points: 30_000, player: %{discord_id: "valid_player"}}),
          score_attrs(%{points: nil, player: %{discord_id: "invalid_score_player"}}),
          score_attrs(%{player: %{discord_id: "valid_player_2"}}),
          score_attrs(%{player: %{discord_id: "valid_player_3"}})
        ])

      assert {:error, changeset} = Records.record_game(leaderboard, attrs)
      assert Ecto.Changeset.traverse_errors(changeset, fn {m, _} -> m end)[:scores]
      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "returns an error when a score player has no discord identifiers or scores are empty" do
      leaderboard = leaderboard_fixture()

      assert {:error, _} =
               Records.record_game(
                 leaderboard,
                 game_attrs([score_attrs(%{player: %{}})])
               )

      assert {:error, changeset} = Records.record_game(leaderboard, game_attrs([]))
      assert %{scores: ["can't be blank"]} = errors_on(changeset)
      assert Records.list_players() == []
    end

    test "rejects invalid rounds and player_count mismatch and rolls back players" do
      leaderboard = leaderboard_fixture()

      bad_rounds_attrs =
        Map.put(
          game_attrs([
            score_attrs(%{player: %{discord_id: "r_tag_1"}}),
            score_attrs(%{player: %{discord_id: "r_tag_2"}}),
            score_attrs(%{player: %{discord_id: "r_tag_3"}}),
            score_attrs(%{player: %{discord_id: "r_tag_4"}})
          ]),
          :rounds,
          8
        )

      assert {:error, changeset} = Records.record_game(leaderboard, bad_rounds_attrs)
      assert %{rounds: ["must be 1 (East-only) or 2 (East-South)"]} = errors_on(changeset)
      assert Records.list_games() == []
      assert Records.list_players() == []

      mismatched_count_attrs =
        Map.put(
          game_attrs([
            score_attrs(%{player: %{discord_id: "c_tag_1"}}),
            score_attrs(%{player: %{discord_id: "c_tag_2"}}),
            score_attrs(%{player: %{discord_id: "c_tag_3"}}),
            score_attrs(%{player: %{discord_id: "c_tag_4"}})
          ]),
          :player_count,
          3
        )

      assert {:error, changeset} = Records.record_game(leaderboard, mismatched_count_attrs)
      assert %{player_count: ["must match the number of scores"]} = errors_on(changeset)
      assert Records.list_games() == []
      assert Records.list_players() == []
    end

    test "rejects duplicate players even when identified by different fields" do
      leaderboard = leaderboard_fixture()
      existing = player_fixture(%{name: "Existing", discord_id: "shared_tag", discord_uid: 777})

      attrs =
        game_attrs([
          score_attrs(%{player: %{discord_uid: "777"}}),
          score_attrs(%{player: %{discord_id: "shared_tag"}}),
          score_attrs(%{player: %{discord_id: "unique_tag_1"}}),
          score_attrs(%{player: %{discord_id: "unique_tag_2"}})
        ])

      assert {:error, changeset} = Records.record_game(leaderboard, attrs)
      assert %{scores: score_errors} = errors_on(changeset)
      assert Enum.count(score_errors, &(&1[:player_id] == ["is duplicated in this game"])) == 2
      assert Records.list_games() == []
      assert Records.list_players() == [existing]
    end
  end

  describe "get_leaderboard_by_slug" do
    import Rinshan.RecordsFixtures

    test "returns leaderboard matching the slug" do
      leaderboard = leaderboard_fixture(%{name: "Club 2026"})
      assert Records.get_leaderboard_by_slug("club-2026").id == leaderboard.id
      assert is_nil(Records.get_leaderboard_by_slug("missing"))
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

    @invalid_attrs %{name: nil, sheets_id: nil, ruleset: nil}

    test "list_leaderboards/0 returns all leaderboards" do
      leaderboard = leaderboard_fixture()
      assert Records.list_leaderboards() == [leaderboard]
    end

    test "get_leaderboard!/1 returns the leaderboard with given id" do
      leaderboard = leaderboard_fixture()
      assert Records.get_leaderboard!(leaderboard.id) == leaderboard
    end

    test "create_leaderboard/1 with valid data creates a leaderboard" do
      valid_attrs = %{name: "some name", sheets_id: "some sheets_id", ruleset: :qcr_2026}

      assert {:ok, %Leaderboard{} = leaderboard} = Records.create_leaderboard(valid_attrs)
      assert leaderboard.name == "some name"
      assert leaderboard.sheets_id == "some sheets_id"
      assert leaderboard.ruleset == :qcr_2026
    end

    test "create_leaderboard/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Records.create_leaderboard(@invalid_attrs)

      assert {:error, %Ecto.Changeset{}} =
               Records.create_leaderboard(%{name: "bad ruleset", ruleset: :qcr_1999})
    end

    test "update_leaderboard/2 with valid data updates the leaderboard" do
      leaderboard = leaderboard_fixture()

      update_attrs = %{
        name: "some updated name",
        sheets_id: "some updated sheets_id",
        ruleset: :qcr_2025
      }

      assert {:ok, %Leaderboard{} = leaderboard} =
               Records.update_leaderboard(leaderboard, update_attrs)

      assert leaderboard.name == "some updated name"
      assert leaderboard.sheets_id == "some updated sheets_id"
      assert leaderboard.ruleset == :qcr_2025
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
