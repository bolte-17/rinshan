defmodule Rinshan.Records.Ratings do
  @moduledoc """
  OpenSkill ratings for leaderboard play.

  ## Model

  Each player carries one **rating** per table size: sanma and yonma are
  tracked independently and never influence each other. A rating persists
  across yearly leaderboards — it is a mutable property of the player,
  not of a board — so a refresh spans every board. Only finishing place
  changes a rating, never margin of victory; tied ranks are broken
  headbump-style (east, south, west, north) by `finish_order/1` even for
  games whose settlement shared uma.

  Every `Score` row stores the player's **post-game** `(mu, sigma)`. The
  rating entering a game is therefore their most recent rated score at
  the same `player_count` (3 sanma, 4 yonma), or `default_rating/0` for
  a debut — which makes per-game changes (`rating_history/2`) derivable
  without extra columns.

  ## Implementation

  Internally a rating is a fold over games in `(played_at, id)` order.
  Inserting a game older than existing ones invalidates every later game
  for its participants; rather than tracking that dependency set,
  `refresh/2` re-walks the fold. With a `:from` boundary it seeds from
  stored priors and processes only newer games; the boundary is honored
  only if everything older is already rated, otherwise the refresh falls
  back to full. Writes skip scores whose values already match, so
  refreshes are idempotent and cheap.

  Insert paths: `rate_and_stamp_new_game/1` (used by
  `Rinshan.Records.record_game/3`) rates a fresh game inline and schedules
  `Rinshan.Records.Ratings.RefreshWorker` only when later games exist. The
  Sheets importer skips inline rating entirely and enqueues one bounded
  refresh per touched player count after each run.
  """

  import Ecto.Query, warn: false
  require Logger

  alias Rinshan.Repo
  alias Rinshan.Records.{Game, Score, Seat}
  alias Rinshan.Records.Ratings.RefreshWorker

  @type player_count :: 3 | 4
  @type rating :: {float(), float()}

  @player_counts [3, 4]
  @seat_positions Enum.with_index(Seat.all())
  # unknown seats sort after every known wind
  @unseated length(Seat.all())

  @doc "The tracked player counts (`3` = sanma, `4` = yonma)."
  @spec player_counts() :: [player_count()]
  def player_counts, do: @player_counts

  @doc "Starting rating for a player with no history at that player count."
  @spec default_rating() :: rating()
  def default_rating, do: Openskill.rating()

  @doc """
  Sorts a game's scores into finishing order for rating purposes.

  Uses the stored `rank` (falling back to `points` descending when ranks
  are missing), then headbump seat precedence, then id so the result is
  total and deterministic - the vendored OpenSkill library ranks purely by
  list position and has no tie support.
  """
  @spec finish_order([Score.t()]) :: [Score.t()]
  def finish_order(scores) do
    tie_key = fn score -> {seat_precedence(score.seat), score.id || score.player_id} end

    if Enum.all?(scores, fn score -> is_integer(score.rank) end) do
      Enum.sort_by(scores, fn score -> {score.rank, tie_key.(score)} end)
    else
      Enum.sort_by(scores, fn score -> {-score.points, tie_key.(score)} end)
    end
  end

  defp seat_precedence(seat), do: Keyword.get(@seat_positions, seat, @unseated)

  @doc """
  Rates one game from player priors, returning `{score, rating}` pairs in
  `finish_order/1` sequence. Priors map `player_id => rating()`; absent
  players start at `default_rating/0`.
  """
  @spec rate_game(%{optional(pos_integer()) => rating()}, [Score.t()]) ::
          [{Score.t(), rating()}]
  def rate_game(priors, scores) do
    ordered = finish_order(scores)

    rating_groups =
      Enum.map(ordered, fn score ->
        [Map.get(priors, score.player_id, default_rating())]
      end)

    ordered
    |> Enum.zip(Openskill.rate(rating_groups))
    |> Enum.map(fn {score, [rating]} -> {score, rating} end)
  end

  @doc """
  Refreshes the rating history for `player_count`, returning
  `%{player_count: _, games: _, updated: _, scope: :full | :incremental}`.

  Options:

  * `:from` - a `DateTime` boundary; only games at/after it are
    refreshed, seeded from stored priors. Silently degrades to a full
    refresh when any older score for that player count is unrated (the boundary
    assumes "everything before is rated and unchanged").
  """
  @spec refresh(player_count(), Keyword.t()) :: %{
          player_count: player_count(),
          games: non_neg_integer(),
          updated: non_neg_integer(),
          scope: :full | :incremental
        }
  def refresh(player_count, opts \\ []) when player_count in @player_counts do
    from = Keyword.get(opts, :from)

    {from, seed} =
      cond do
        is_nil(from) ->
          {nil, %{}}

        unrated_before?(player_count, from) ->
          Logger.info(
            "[Ratings] unrated history before boundary; refreshing player_count #{player_count} fully"
          )

          {nil, %{}}

        true ->
          {from, last_ratings_before(player_count, from)}
      end

    games = games_after(player_count, from)
    {:ok, updated} = Repo.transaction(fn -> refresh_walk(games, seed) end)

    %{
      player_count: player_count,
      games: length(games),
      updated: updated,
      scope: if(from, do: :incremental, else: :full)
    }
  end

  # fold over chronological games: rate from accumulated priors, stamp
  # only scores whose stored values actually differ
  defp refresh_walk(games, seed) do
    {_ratings, writes} =
      Enum.reduce(games, {seed, 0}, fn game, {ratings, writes} ->
        entries = rate_game(ratings, game.scores)
        updates = Enum.reduce(entries, 0, &writes_score/2)
        merged = Map.merge(ratings, Map.new(entries, fn {s, r} -> {s.player_id, r} end))

        {merged, writes + updates}
      end)

    writes
  end

  defp writes_score({score, rating}, acc) do
    if changed?(score, rating) do
      {mu, sigma} = rating

      {count, _} =
        Score
        |> where([s], s.id == ^score.id)
        |> Repo.update_all(set: [skill_mu: mu, skill_sigma: sigma])

      acc + count
    else
      acc
    end
  end

  defp changed?(score, {mu, sigma}), do: score.skill_mu != mu or score.skill_sigma != sigma

  defp games_after(player_count, from) do
    query =
      from(g in Game,
        where: g.player_count == ^player_count,
        order_by: [asc: g.played_at, asc: g.id],
        preload: [scores: []]
      )

    query = if(from, do: from([g] in query, where: g.played_at >= ^from), else: query)
    Repo.all(query)
  end

  defp unrated_before?(player_count, %DateTime{} = from) do
    from(s in Score,
      join: g in assoc(s, :game),
      where: g.player_count == ^player_count and g.played_at < ^from and is_nil(s.skill_mu)
    )
    |> Repo.exists?()
  end

  @doc """
  Each player's most recent rating strictly before `before` for `player_count`,
  falling back to `default_rating/0` for unrated or absent players.

  Options:

  * `:game_id` - when rating a just-inserted game sharing its
    `played_at` with older games, exclude same-timestamp games with
    greater ids (only smaller ids are "prior").
  * `:player_ids` - restrict the scan to the relevant players.
  """
  @spec last_ratings_before(player_count(), DateTime.t(), Keyword.t()) ::
          %{pos_integer() => rating()}
  def last_ratings_before(player_count, %DateTime{} = before, opts \\ []) do
    game_id = Keyword.get(opts, :game_id)
    player_ids = Keyword.get(opts, :player_ids)

    query =
      from(s in Score,
        join: g in assoc(s, :game),
        where: g.player_count == ^player_count,
        order_by: [asc: g.played_at, asc: g.id],
        select: {s.player_id, s.skill_mu, s.skill_sigma}
      )

    query =
      if game_id do
        from([s, g] in query,
          where: g.played_at < ^before or (g.played_at == ^before and g.id < ^game_id)
        )
      else
        from([s, g] in query, where: g.played_at < ^before)
      end

    query =
      if is_list(player_ids) do
        from([s, g] in query, where: s.player_id in ^player_ids)
      else
        query
      end

    query
    |> Repo.all()
    |> Enum.reduce(%{}, fn {player_id, mu, sigma}, acc ->
      Map.put(acc, player_id, rating_or_default(mu, sigma))
    end)
  end

  defp rating_or_default(mu, sigma) when is_float(mu) and is_float(sigma), do: {mu, sigma}
  defp rating_or_default(_mu, _sigma), do: default_rating()

  @doc """
  Rates a just-inserted game **within its own transaction**: stamps
  `skill_mu`/`skill_sigma` on its scores from stored priors and schedules
  a rating refresh when any participant has later games (backfill).

  Returns the game with reloaded scores.
  """
  @spec rate_and_stamp_new_game(Game.t()) :: Game.t()
  def rate_and_stamp_new_game(%Game{} = game) do
    player_count = game.player_count
    player_ids = Enum.map(game.scores, & &1.player_id)

    priors =
      last_ratings_before(player_count, game.played_at, game_id: game.id, player_ids: player_ids)

    for {score, {mu, sigma}} <- rate_game(priors, game.scores) do
      score |> Ecto.Changeset.change(skill_mu: mu, skill_sigma: sigma) |> Repo.update!()
    end

    if later_games?(player_count, game, player_ids) do
      {:ok, _job} = RefreshWorker.schedule(player_count, game.played_at)
    end

    Repo.preload(game, [scores: [:player]], force: true)
  end

  defp later_games?(player_count, %Game{} = game, player_ids) do
    from(s in Score,
      join: g in assoc(s, :game),
      where: g.player_count == ^player_count and s.player_id in ^player_ids,
      where:
        g.played_at > ^game.played_at or
          (g.played_at == ^game.played_at and g.id > ^game.id)
    )
    |> Repo.exists?()
  end

  @doc """
  Schedules one bounded refresh per player count from a
  `%{player_count => earliest inserted played_at}` map, returning the player counts
  enqueued. `dry_run: true` schedules nothing.
  """
  @spec enqueue_refreshes(%{player_count() => DateTime.t()}, Keyword.t()) :: [player_count()]
  def enqueue_refreshes(bounds, opts \\ []) do
    if Keyword.get(opts, :dry_run, false) do
      []
    else
      for {player_count, from} <- bounds do
        {:ok, _job} = RefreshWorker.schedule(player_count, from)
        player_count
      end
      |> Enum.sort()
    end
  end

  @doc "The player's latest rating for `player_count`, or `default_rating/0`."
  @spec current_rating(pos_integer(), player_count()) :: rating()
  def current_rating(player_id, player_count) when player_count in @player_counts do
    result =
      from(s in Score,
        join: g in assoc(s, :game),
        where: s.player_id == ^player_id and g.player_count == ^player_count,
        order_by: [desc: g.played_at, desc: g.id, desc: s.id],
        limit: 1,
        select: {s.skill_mu, s.skill_sigma}
      )
      |> Repo.one()

    case result do
      {mu, sigma} -> rating_or_default(mu, sigma)
      nil -> default_rating()
    end
  end

  @doc """
  Latest rating per player for a batch of players, as a map keyed by
  player id. Players with no rated game at that player count are **absent**
  (untracked), unlike `current_rating/2` which defaults; walks past
  unrated newest rows so a pending refresh degrades gracefully.

  Options:

  * `:leaderboard_id` - restrict the walk to games on one leaderboard,
    yielding each player's rating **as of their last game on that board**
    (the chain itself remains global per player count).
  """
  @spec current_ratings([pos_integer()], player_count(), Keyword.t()) ::
          %{pos_integer() => rating()}
  def current_ratings(player_ids, player_count, opts \\ []) when player_count in @player_counts do
    leaderboard_id = Keyword.get(opts, :leaderboard_id)

    query =
      from(s in Score,
        join: g in assoc(s, :game),
        where: s.player_id in ^player_ids and g.player_count == ^player_count,
        order_by: [asc: s.player_id, desc: g.played_at, desc: g.id, desc: s.id],
        select: {s.player_id, s.skill_mu, s.skill_sigma}
      )

    query =
      if leaderboard_id do
        from([s, g] in query, where: g.leaderboard_id == ^leaderboard_id)
      else
        query
      end

    query
    |> Repo.all()
    |> Enum.reduce(%{}, fn
      {player_id, mu, sigma}, acc when is_float(mu) and is_float(sigma) ->
        Map.put_new(acc, player_id, {mu, sigma})

      _row, acc ->
        acc
    end)
  end

  @doc """
  Latest rated `{mu, sigma}` for each player strictly before `cutoff` at
  `player_count`, walking the global per-table-size rating chain.

  Players with no rated games before `cutoff` are omitted from the map.
  """
  @spec ratings_before([pos_integer()], player_count(), DateTime.t()) :: %{
          pos_integer() => rating()
        }
  def ratings_before(player_ids, player_count, %DateTime{} = cutoff)
      when player_count in @player_counts do
    from(s in Score,
      join: g in assoc(s, :game),
      where:
        s.player_id in ^player_ids and g.player_count == ^player_count and g.played_at < ^cutoff,
      order_by: [asc: s.player_id, desc: g.played_at, desc: g.id, desc: s.id],
      select: {s.player_id, s.skill_mu, s.skill_sigma}
    )
    |> Repo.all()
    |> Enum.reduce(%{}, fn
      {player_id, mu, sigma}, acc when is_float(mu) and is_float(sigma) ->
        Map.put_new(acc, player_id, {mu, sigma})

      _row, acc ->
        acc
    end)
  end

  @doc """
  An ordinal rating scaled to ELO-like integers (`mu - 3 sigma`, times
  one hundred, rounded), the display convention carried over from the
  prototype.
  """
  @spec ordinal_points(rating()) :: integer()
  def ordinal_points(rating), do: round(Openskill.ordinal(rating) * 100)

  @doc """
  Per-player rating display data for a preloaded game:
  `%{player_id => %{rating: post_game_rating, delta: integer | nil}}`.

  The delta is the ELO-style points moved in that game (ordinal points
  after minus before, both rounded, so displayed values add up).
  Debutants get `delta: nil` - there is no settled prior to diff
  against. Scores still awaiting their refresh are omitted from the map.
  """
  @spec game_rating_deltas(Game.t()) :: %{
          pos_integer() => %{rating: rating(), delta: integer() | nil}
        }
  def game_rating_deltas(%Game{} = game) do
    player_ids = Enum.map(game.scores, & &1.player_id)

    priors =
      last_ratings_before(game.player_count, game.played_at,
        game_id: game.id,
        player_ids: player_ids
      )

    for score <- game.scores,
        is_float(score.skill_mu),
        into: %{} do
      after_rating = {score.skill_mu, score.skill_sigma}
      before = Map.fetch(priors, score.player_id)

      delta =
        case before do
          {:ok, prior} -> ordinal_points(after_rating) - ordinal_points(prior)
          :error -> nil
        end

      {score.player_id, %{rating: after_rating, delta: delta}}
    end
  end

  @doc """
  The player's rated games in `player_count`, oldest first, each with the
  rating `:before` and `:after` the game - the per-game change data for
  history displays. Unrated rows (incomplete chain) are omitted.
  """
  @spec rating_history(pos_integer(), player_count()) :: [map()]
  def rating_history(player_id, player_count) when player_count in @player_counts do
    rows =
      from(s in Score,
        join: g in assoc(s, :game),
        where: s.player_id == ^player_id and g.player_count == ^player_count,
        order_by: [asc: g.played_at, asc: g.id, asc: s.id],
        select: %{
          game_id: g.id,
          played_at: g.played_at,
          rank: s.rank,
          mu: s.skill_mu,
          sigma: s.skill_sigma
        }
      )
      |> Repo.all()

    {_last, history} =
      Enum.reduce(rows, {default_rating(), []}, fn row, {before, acc} ->
        case {row.mu, row.sigma} do
          {mu, sigma} when is_float(mu) and is_float(sigma) ->
            after_rating = {mu, sigma}
            entry = Map.merge(row, %{before: before, after: after_rating})
            {after_rating, [entry | acc]}

          _unrated ->
            {before, acc}
        end
      end)

    Enum.reverse(history)
  end
end
