defmodule Rinshan.RecordsRaceTest do
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Rinshan.Records
  alias Rinshan.Records.{Game, Player, Score}
  alias Rinshan.Repo

  @race_uids [9_876_543_210, 9_876_543_211]
  @race_tags ["race_tag_only_winner"]

  setup do
    Sandbox.mode(Repo, :manual)
    :ok = Sandbox.checkout(Repo)

    on_exit(fn ->
      Sandbox.mode(Repo, :manual)
      :ok = Sandbox.checkout(Repo, sandbox: false)

      committed_player_ids =
        from p in Player,
          where: p.discord_uid in ^@race_uids or p.discord_id in ^@race_tags,
          select: p.id

      Repo.delete_all(from s in Score, where: s.player_id in subquery(committed_player_ids))

      Repo.delete_all(
        from p in Player, where: p.discord_uid in ^@race_uids or p.discord_id in ^@race_tags
      )

      :ok = Sandbox.checkin(Repo)
      Sandbox.mode(Repo, :auto)
    end)

    leaderboard =
      Repo.insert!(%Rinshan.Records.Leaderboard{
        name: "Race Test LB #{System.unique_integer([:positive])}",
        ruleset: :qcr_2026
      })

    %{leaderboard: leaderboard}
  end

  test "retries and reuses a player inserted concurrently on discord_uid", %{
    leaderboard: leaderboard
  } do
    uid = 9_876_543_210

    winner_attrs = %{name: "Concurrent Winner", discord_uid: uid}

    result =
      with_concurrent_insert_between_lookup_and_insert(
        uid,
        winner_attrs,
        fn ->
          Records.record_game(
            leaderboard,
            game_attrs([
              %{
                seat: "east",
                player: %{discord_uid: to_string(uid)},
                points: 30_000,
                plus_minus_tenths: 50
              },
              score_for("south", "other_race_tag_1"),
              score_for("west", "other_race_tag_2"),
              score_for("north", "other_race_tag_3")
            ])
          )
        end
      )

    assert {:ok, game} = result
    assert length(game.scores) == 4

    winner = Repo.get_by(Player, discord_uid: uid)
    assert winner
    assert winner.name == "Concurrent Winner"

    winner_scores = Enum.filter(game.scores, &(&1.player_id == winner.id))
    assert [%{points: 30_000}] = winner_scores
    assert length(Enum.uniq(Enum.map(game.scores, & &1.player_id))) == 4

    assert Repo.aggregate(from(p in Player, where: p.discord_uid == ^uid), :count, :id) == 1
    assert Repo.aggregate(Game, :count, :id) == 1
  end

  test "retries and reuses a player inserted concurrently on discord_id", %{
    leaderboard: leaderboard
  } do
    tag = "race_tag_only_winner"
    winner_attrs = %{name: "Concurrent Tag Winner", discord_id: tag}

    result =
      with_concurrent_insert_between_lookup_and_insert(
        tag,
        winner_attrs,
        fn ->
          Records.record_game(
            leaderboard,
            game_attrs([
              score_for("east", tag),
              score_for("south", "other_race_tag_4"),
              score_for("west", "other_race_tag_5"),
              score_for("north", "other_race_tag_6")
            ])
          )
        end
      )

    assert {:ok, game} = result
    assert length(game.scores) == 4

    winner = Repo.get_by(Player, discord_id: tag)
    assert winner
    assert winner.name == "Concurrent Tag Winner"
    assert winner.id in Enum.map(game.scores, & &1.player_id)

    assert Repo.aggregate(from(p in Player, where: p.discord_id == ^tag), :count, :id) == 1
    assert Repo.aggregate(Game, :count, :id) == 1
  end

  defp score_for(seat, tag) do
    %{seat: seat, player: %{discord_id: tag}, points: 25_000, plus_minus_tenths: 0}
  end

  defp game_attrs(scores) do
    %{played_at: ~U[2026-05-01 18:00:00Z], rounds: 2, scores: scores}
  end

  # Uses a one-shot telemetry hook on the test process's first lookup SELECT to
  # commit a conflicting player on a separate DB connection before the INSERT.
  defp with_concurrent_insert_between_lookup_and_insert(
         expected_param,
         winner_attrs,
         fun
       ) do
    owner_pid = self()
    handler_id = "race-insert-#{System.unique_integer([:positive])}"

    {:ok, agent} = Agent.start(fn -> %{triggered?: false, winner: nil} end)

    :ok =
      :telemetry.attach(
        handler_id,
        [:rinshan, :repo, :query],
        fn _event, _measurements, metadata, _config ->
          should_trigger? =
            self() == owner_pid and
              metadata[:repo] == Repo and
              is_binary(metadata[:query]) and
              String.starts_with?(metadata[:query], "SELECT") and
              metadata[:query] =~ ~s(FROM "players") and
              expected_param in (metadata[:params] || [])

          if should_trigger? do
            trigger? =
              Agent.get_and_update(agent, fn
                %{triggered?: false} = state -> {true, %{state | triggered?: true}}
                state -> {false, state}
              end)

            if trigger? do
              worker_pid =
                spawn(fn ->
                  :ok = Sandbox.checkout(Repo, sandbox: false)

                  result =
                    case Repo.insert(Player.changeset(%Player{}, winner_attrs)) do
                      {:ok, player} -> {:ok, player}
                      {:error, changeset} -> {:error, changeset}
                    end

                  :ok = Sandbox.checkin(Repo)
                  send(owner_pid, {:concurrent_insert_done, self(), result})
                end)

              winner =
                receive do
                  {:concurrent_insert_done, ^worker_pid, {:ok, player}} ->
                    player

                  {:concurrent_insert_done, ^worker_pid, {:error, changeset}} ->
                    raise "concurrent player insert failed: #{inspect(changeset.errors)}"
                after
                  5_000 -> raise "timed out waiting for concurrent player insert"
                end

              Agent.update(agent, &Map.put(&1, :winner, winner))
            end
          end
        end,
        nil
      )

    try do
      result = fun.()
      state = Agent.get(agent, & &1)

      assert state.triggered?,
             "expected the concurrent insert hook to trigger for #{inspect(expected_param)}"

      assert state.winner, "expected a concurrently inserted player"
      result
    after
      :telemetry.detach(handler_id)
      Agent.stop(agent)
    end
  end
end
