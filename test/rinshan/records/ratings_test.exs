defmodule Rinshan.Records.RatingsTest do
  use Rinshan.DataCase
  use Oban.Testing, repo: Rinshan.Repo

  import ExUnit.CaptureLog

  alias Rinshan.Repo
  alias Rinshan.Records
  alias Rinshan.Records.{Player, Ratings, Score}
  alias Rinshan.Records.Ratings.RefreshWorker
  alias Rinshan.RecordsFixtures

  # Dummy handles only (project policy: never real players in fixtures)
  @players ~w(alpha beta gamma delta epsilon zeta eta theta)
  @seats [:east, :south, :west, :north]

  defp score(tag, rank, seat, points) do
    %{
      seat: seat,
      points: points,
      penalty: 0,
      rank: rank,
      uma: 0,
      plus_minus_tenths: 0,
      player: %{discord_id: tag}
    }
  end

  # field of tags placed 1..n, seats in wind order
  defp field(tags) do
    tags
    |> Enum.zip(@seats)
    |> Enum.with_index(1)
    |> Enum.map(fn {{tag, seat}, rank} -> score(tag, rank, seat, 40_000 - rank * 5_000) end)
  end

  defp record(leaderboard, played_at, tags, opts \\ []) do
    {:ok, game} =
      Records.record_game(
        leaderboard,
        %{
          played_at: played_at,
          rounds: 2,
          scores: field(tags)
        },
        opts
      )

    game
  end

  defp yonma(played_at, tags, opts \\ []) do
    record(RecordsFixtures.leaderboard_fixture(), played_at, tags, opts)
  end

  defp sanma(played_at, tags, opts \\ []) do
    {:ok, game} =
      Records.record_game(
        RecordsFixtures.leaderboard_fixture(),
        %{
          played_at: played_at,
          rounds: 2,
          scores: field(Enum.take(tags, 3))
        },
        opts
      )

    game
  end

  defp player(tag), do: Repo.get_by!(Player, discord_id: tag)

  defp score_row(%Score{id: id}), do: Repo.get!(Score, id)

  # independent fold oracle: rates purely from loaded structs in chain order
  defp fold_oracle(games) do
    Enum.reduce(games, {%{}, []}, fn game, {ratings, acc} ->
      entries = Ratings.rate_game(ratings, game.scores)

      {Map.merge(ratings, Map.new(entries, fn {s, r} -> {s.player_id, r} end)), [entries | acc]}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp assert_scores_match(entries) do
    for {score, {mu, sigma}} <- entries do
      stored = score_row(score)
      assert {stored.skill_mu, stored.skill_sigma} == {mu, sigma}
    end
  end

  describe "finish_order/1" do
    test "orders by rank, breaking equal ranks headbump-style then by id" do
      scores = [
        %Score{id: 4, rank: 2, seat: :west, player_id: 1, points: 0},
        %Score{id: 1, rank: 1, seat: :north, player_id: 2, points: 0},
        %Score{id: 2, rank: 2, seat: :east, player_id: 3, points: 0},
        %Score{id: 3, rank: 3, seat: :south, player_id: 4, points: 0}
      ]

      assert [%Score{id: 1}, %Score{id: 2}, %Score{id: 4}, %Score{id: 3}] =
               Ratings.finish_order(scores)
    end

    test "falls back to points descending when any rank is missing" do
      scores = [
        %Score{id: 1, rank: 1, seat: :east, player_id: 1, points: 20_000},
        %Score{id: 2, rank: nil, seat: :west, player_id: 2, points: 40_000}
      ]

      assert [%Score{id: 2}, %Score{id: 1}] = Ratings.finish_order(scores)
    end

    test "unseated scores sort after every known wind" do
      scores = [
        %Score{id: 1, rank: 3, seat: nil, player_id: 1, points: 0},
        %Score{id: 2, rank: 3, seat: :north, player_id: 2, points: 0}
      ]

      assert [%Score{id: 2}, %Score{id: 1}] = Ratings.finish_order(scores)
    end
  end

  describe "rate_game/2" do
    test "an all-default field rewards placing higher and punishes lower" do
      game = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4))
      entries = Ratings.rate_game(%{}, game.scores)

      {default_mu, default_sigma} = Ratings.default_rating()
      mus = Enum.map(entries, fn {_score, {mu, _sigma}} -> mu end)
      sigmas = Enum.map(entries, fn {_score, {_mu, sigma}} -> sigma end)

      assert mus == Enum.sort(mus, :desc)
      assert hd(mus) > default_mu
      assert List.last(mus) < default_mu
      assert Enum.all?(sigmas, &(&1 < default_sigma))
    end

    test "uses supplied priors instead of defaults" do
      game = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4))
      [{winner, {winner_mu, _}} | _] = Ratings.rate_game(%{}, game.scores)

      # a strong prior placing 1st against the same field gains less
      [{^winner, {boosted_mu, _}} | _] =
        Ratings.rate_game(%{winner.player_id => {60.0, 10.0}}, game.scores)

      assert boosted_mu - 60.0 < winner_mu - elem(Ratings.default_rating(), 0)
    end
  end

  describe "record_game inline rating" do
    test "rates the newest game within the insert, scheduling nothing" do
      game = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4))

      assert Enum.all?(game.scores, fn s -> is_float(s.skill_mu) and is_float(s.skill_sigma) end)
      assert_scores_match(fold_oracle([game]) |> hd())
      assert all_enqueued(worker: RefreshWorker) == []
    end

    test "skip_ratings leaves scores unrated" do
      game = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)

      assert Enum.all?(game.scores, &is_nil(&1.skill_mu))
      assert all_enqueued(worker: RefreshWorker) == []
    end

    test "a backfilled game keeps its own row correct and enqueues a cascade" do
      lb = RecordsFixtures.leaderboard_fixture()

      later = record(lb, ~U[2026-04-15 19:00:00Z], Enum.take(@players, 4))
      later_alpha_before = later.scores |> Ratings.finish_order() |> hd() |> then(& &1.skill_mu)

      earlier = record(lb, ~U[2026-04-01 19:00:00Z], Enum.take(@players, 4))

      # the earlier game's own scores are rated from its (empty) history
      assert Enum.all?(earlier.scores, &is_float(&1.skill_mu))

      assert [job] = all_enqueued(worker: RefreshWorker)
      assert job.args == %{"player_count" => 4, "from" => "2026-04-01T19:00:00Z"}
      assert job.worker == "Rinshan.Records.Ratings.RefreshWorker"

      # cascade not yet applied: later game still holds its pre-backfill value
      assert later_alpha_before != nil

      assert score_row(later.scores |> Ratings.finish_order() |> hd()).skill_mu ==
               later_alpha_before

      assert perform_job(RefreshWorker, job.args) == :ok
      [later_entries] = fold_oracle([earlier, later]) |> Enum.drop(1)
      assert_scores_match(later_entries)

      assert score_row(later.scores |> Ratings.finish_order() |> hd()).skill_mu !=
               later_alpha_before
    end

    test "a backfill disjoint from later games needs no cascade" do
      lb = RecordsFixtures.leaderboard_fixture()

      record(lb, ~U[2026-04-15 19:00:00Z], ~w(alpha beta gamma delta))
      # earlier, but none of its players appear in the later game
      record(lb, ~U[2026-04-01 19:00:00Z], ~w(epsilon zeta eta theta))

      assert all_enqueued(worker: RefreshWorker) == []
    end
  end

  describe "refresh/2" do
    test "is idempotent: a second full refresh writes nothing" do
      yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)
      yonma(~U[2026-04-08 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)

      assert Ratings.refresh(4) == %{player_count: 4, games: 2, updated: 8, scope: :full}
      assert Ratings.refresh(4) == %{player_count: 4, games: 2, updated: 0, scope: :full}
    end

    test "bounded refresh touches only games at/after the boundary" do
      old = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)
      Ratings.refresh(4)
      old = Repo.preload(old, :scores, force: true)
      old_snapshot = Enum.map(old.scores, &{&1.id, &1.skill_mu, &1.skill_sigma})

      fresh = yonma(~U[2026-04-08 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)

      assert Ratings.refresh(4, from: ~U[2026-04-08 19:00:00Z]) ==
               %{player_count: 4, games: 1, updated: 4, scope: :incremental}

      # untouched history
      for {id, mu, sigma} <- old_snapshot,
          do:
            assert(
              score_row(%Score{id: id}).skill_mu == mu and
                score_row(%Score{id: id}).skill_sigma == sigma
            )

      # new game matches the full-history oracle (seeded priors == stored chain)
      assert_scores_match(fold_oracle([old, fresh]) |> List.last())
    end

    test "a boundary with unrated history silently degrades to full refresh" do
      yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)
      yonma(~U[2026-04-08 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)

      summary = Ratings.refresh(4, from: ~U[2026-04-08 19:00:00Z])

      # full scope: older games are in the walk, not just the boundary one
      assert summary.scope == :full
      assert summary.games == 2
      assert summary.updated == 8
    end

    test "sanma and yonma ratings are independent" do
      lb = RecordsFixtures.leaderboard_fixture()
      yonma_game = record(lb, ~U[2026-04-01 19:00:00Z], Enum.take(@players, 4))
      sanma_game = sanma(~U[2026-04-08 19:00:00Z], Enum.take(@players, 4))

      assert sanma_game.player_count == 3
      assert length(sanma_game.scores) == 3

      # the sanma game was rated purely from defaults - no yonma priors leak in
      assert_scores_match(fold_oracle([sanma_game]) |> hd())

      alpha_id = player("alpha").id
      assert Ratings.current_rating(alpha_id, 3) != Ratings.current_rating(alpha_id, 4)

      # and a full sanma refresh cannot disturb yonma rows
      yonma_alpha = Enum.find(yonma_game.scores, &(&1.player_id == alpha_id))
      yonma_snapshot = {score_row(yonma_alpha).skill_mu, score_row(yonma_alpha).skill_sigma}

      Ratings.refresh(3)

      assert {score_row(yonma_alpha).skill_mu, score_row(yonma_alpha).skill_sigma} ==
               yonma_snapshot
    end

    test "ratings persist across yearly leaderboards" do
      t1 = ~U[2026-04-01 19:00:00Z]
      t2 = ~U[2027-04-01 19:00:00Z]

      first =
        record(
          RecordsFixtures.leaderboard_fixture(%{name: "Club 2026"}),
          t1,
          Enum.take(@players, 4)
        )

      second =
        record(
          RecordsFixtures.leaderboard_fixture(%{name: "Club 2027", ruleset: :qcr_2027}),
          t2,
          Enum.take(@players, 4)
        )

      assert first.leaderboard_id != second.leaderboard_id
      expected = fold_oracle([first, second]) |> List.last()
      assert_scores_match(expected)
    end
  end

  describe "current_ratings/2" do
    test "returns each tracked player's latest rating; untracked players are absent" do
      lb = RecordsFixtures.leaderboard_fixture()
      field = Enum.take(@players, 4)
      record(lb, ~U[2026-04-01 19:00:00Z], field)
      record(lb, ~U[2026-04-08 19:00:00Z], field)

      alpha = player("alpha")
      ratings = Ratings.current_ratings([alpha.id], 4)

      assert ratings[alpha.id] == Ratings.current_rating(alpha.id, 4)
      # no sanma history in this player_count at all -> absent from the map
      assert Ratings.current_ratings([alpha.id], 3) == %{}
      assert Ratings.current_ratings([], 3) == %{}
    end

    test "walks past an unrated newest row" do
      lb = RecordsFixtures.leaderboard_fixture()
      field = Enum.take(@players, 4)
      rated = record(lb, ~U[2026-04-01 19:00:00Z], field)
      record(lb, ~U[2026-04-08 19:00:00Z], field, skip_ratings: true)

      alpha = player("alpha")
      winner = Enum.find(rated.scores, &(&1.player_id == alpha.id))

      assert Ratings.current_ratings([alpha.id], 4)[alpha.id] ==
               {winner.skill_mu, winner.skill_sigma}
    end

    test "leaderboard_id freezes ratings at each player's last game on that board" do
      board_2026 = RecordsFixtures.leaderboard_fixture(%{name: "Club 2026"})
      board_2027 = RecordsFixtures.leaderboard_fixture(%{name: "Club 2027", ruleset: :qcr_2027})
      field = Enum.take(@players, 4)

      game_2026 = record(board_2026, ~U[2026-04-01 19:00:00Z], field)
      game_2027 = record(board_2027, ~U[2027-04-01 19:00:00Z], field)

      alpha = player("alpha")
      alpha_2026 = Enum.find(game_2026.scores, &(&1.player_id == alpha.id))
      alpha_2027 = Enum.find(game_2027.scores, &(&1.player_id == alpha.id))

      # unscoped remains the global chain latest
      assert Ratings.current_ratings([alpha.id], 4)[alpha.id] ==
               {alpha_2027.skill_mu, alpha_2027.skill_sigma}

      assert Ratings.current_ratings([alpha.id], 4, leaderboard_id: board_2026.id)[alpha.id] ==
               {alpha_2026.skill_mu, alpha_2026.skill_sigma}

      # and the rankings table uses the board-scoped value
      rating_of = fn rows -> Enum.find(rows, &(&1.id == alpha.id)).rating end

      assert board_2026 |> Records.get_leaderboard_rankings(4) |> rating_of.() ==
               {alpha_2026.skill_mu, alpha_2026.skill_sigma}

      assert board_2027 |> Records.get_leaderboard_rankings(4) |> rating_of.() ==
               {alpha_2027.skill_mu, alpha_2027.skill_sigma}
    end
  end

  describe "game_rating_deltas/1" do
    test "debut games have ratings but no deltas" do
      game = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4))
      deltas = Ratings.game_rating_deltas(game)

      assert map_size(deltas) == 4

      assert Enum.all?(deltas, fn {_id, %{rating: {mu, _}, delta: delta}} ->
               is_float(mu) and is_nil(delta)
             end)
    end

    test "repeat players get integer ELO-style deltas matching stored ratings" do
      lb = RecordsFixtures.leaderboard_fixture()
      field = Enum.take(@players, 4)
      first = record(lb, ~U[2026-04-01 19:00:00Z], field)
      second = record(lb, ~U[2026-04-08 19:00:00Z], Enum.reverse(field))

      alpha = player("alpha")
      before_rating = Enum.find(first.scores, &(&1.player_id == alpha.id))
      after_rating = Enum.find(second.scores, &(&1.player_id == alpha.id))

      expected =
        Ratings.ordinal_points({after_rating.skill_mu, after_rating.skill_sigma}) -
          Ratings.ordinal_points({before_rating.skill_mu, before_rating.skill_sigma})

      assert %{delta: delta} = Map.fetch!(Ratings.game_rating_deltas(second), alpha.id)
      assert delta == expected

      # alpha came last in the second game against a known field
      assert delta < 0
    end

    test "games awaiting refresh yield no display data" do
      game = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)
      assert Ratings.game_rating_deltas(game) == %{}
    end
  end

  describe "read helpers" do
    test "current_rating defaults for untracked players" do
      assert Ratings.current_rating(999_999, 4) == Ratings.default_rating()
    end

    test "rating_history threads before/after across games" do
      lb = RecordsFixtures.leaderboard_fixture()

      record(lb, ~U[2026-04-01 19:00:00Z], @players |> Enum.take(4))
      record(lb, ~U[2026-04-08 19:00:00Z], @players |> Enum.take(4) |> Enum.reverse())

      alpha = player("alpha")
      history = Ratings.rating_history(alpha.id, 4)

      assert [first, second] = history
      assert first.before == Ratings.default_rating()
      assert second.before == first.after
      assert second.after == Ratings.current_rating(alpha.id, 4)
    end

    test "rating_history omits unrated rows" do
      lb = RecordsFixtures.leaderboard_fixture()
      record(lb, ~U[2026-04-01 19:00:00Z], Enum.take(@players, 4))
      record(lb, ~U[2026-04-08 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)

      assert [%{game_id: id1}] = Ratings.rating_history(player("alpha").id, 4)

      assert id1 ==
               Repo.one(
                 from(g in Rinshan.Records.Game, select: g.id, order_by: g.played_at, limit: 1)
               )
    end
  end

  describe "RefreshWorker" do
    test "schedule/2 coalesces identical pending jobs" do
      from = ~U[2026-04-01 19:00:00Z]

      assert {:ok, %Oban.Job{}} = RefreshWorker.schedule(4, from)
      assert {:ok, _} = RefreshWorker.schedule(4, from)
      assert length(all_enqueued(worker: RefreshWorker)) == 1
    end

    test "schedule/2 rejects unknown player_counts" do
      assert {:error, {:invalid_player_count, 5}} = RefreshWorker.schedule(5)
    end

    test "perform discards malformed args instead of retrying forever" do
      log =
        capture_log(fn ->
          assert perform_job(RefreshWorker, %{"player_count" => 5}) == :ok
        end)

      assert log =~ "discarding malformed refresh job"
    end

    test "perform without a boundary runs a full refresh" do
      game = yonma(~U[2026-04-01 19:00:00Z], Enum.take(@players, 4), skip_ratings: true)

      assert perform_job(RefreshWorker, %{"player_count" => 4}) == :ok

      assert Enum.all?(Repo.preload(game, :scores, force: true).scores, fn s ->
               is_float(s.skill_mu) and is_float(s.skill_sigma)
             end)
    end
  end

  describe "enqueue_refreshes/2" do
    test "schedules one job per player count with its bound" do
      bounds = %{3 => ~U[2026-04-01 19:00:00Z], 4 => ~U[2026-04-05 19:00:00Z]}

      assert Ratings.enqueue_refreshes(bounds) == [3, 4]

      enqueued =
        all_enqueued(worker: RefreshWorker)
        |> Enum.map(&{&1.args["player_count"], &1.args["from"]})
        |> Enum.sort()

      assert enqueued == [{3, "2026-04-01T19:00:00Z"}, {4, "2026-04-05T19:00:00Z"}]
    end

    test "dry runs schedule nothing" do
      assert Ratings.enqueue_refreshes(%{4 => ~U[2026-04-01 19:00:00Z]}, dry_run: true) ==
               []

      assert all_enqueued(worker: RefreshWorker) == []
    end
  end
end
