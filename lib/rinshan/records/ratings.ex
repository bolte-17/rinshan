defmodule Rinshan.Records.Ratings do
  @moduledoc """
  OpenSkill rating chains for leaderboard play.

  ## Model

  Ratings are maintained per **division** - sanma (`player_count: 3`) and
  yonma (`player_count: 4`) are independent chains that persist across
  yearly leaderboards, so a refresh spans every board. Only finishing place
  affects ratings, never margin of victory; tied ranks are broken
  headbump-style (east, south, west, north) by `finish_order/1` even for
  games whose settlement shared uma.

  Every `Score` row stores the player's **post-game** `(mu, sigma)`. The
  rating entering a game is therefore the most recent rated score in the
  same division, or `default_rating/0` for a debut, which makes per-game
  changes (`rating_history/2`) derivable without extra columns.

  ## Refresh is the cascade fixer

  The chain is a fold over games in `(played_at, id)` order. Inserting a
  game older than existing ones invalidates every later game for its
  participants; rather than tracking that dependency set, `refresh/2`
  refreshes the chain. With a `:from` boundary it seeds the fold from
  stored priors and processes only newer games; the boundary is honored
  only if everything older is already rated, otherwise the refresh falls
  back to full. Writes skip scores whose values already match, so refreshes
  are idempotent and cheap.

  Insert paths: `rate_and_stamp_new_game/1` (used by
  `Rinshan.Records.record_game/3`) rates a fresh game inline and schedules
  `Rinshan.Records.Ratings.RefreshWorker` only when later games exist. The
  Sheets importer skips inline rating entirely and enqueues one bounded
  refresh per touched division after each run.
  """

  import Ecto.Query, warn: false
  require Logger

  alias Rinshan.Repo
  alias Rinshan.Records.{Game, Score, Seat}
  alias Rinshan.Records.Ratings.RefreshWorker

  @type division :: 3 | 4
  @type rating :: {float(), float()}

  @divisions [3, 4]
  @seat_positions Enum.with_index(Seat.all())
  # unknown seats sort after every known wind
  @unseated length(Seat.all())

  @doc "The tracked divisions (`3` = sanma, `4` = yonma)."
  @spec divisions() :: [division()]
  def divisions, do: @divisions

  @doc "Starting rating for a player with no history in the division."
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
  Refreshes the rating chain for `division`, returning
  `%{division: _, games: _, updated: _, scope: :full | :incremental}`.

  Options:

  * `:from` - a `DateTime` boundary; only games at/after it are
    refreshed, seeded from stored priors. Silently degrades to a full
    refresh when any older score in the division is unrated (the boundary
    assumes "everything before is rated and unchanged").
  """
  @spec refresh(division(), Keyword.t()) :: %{
          division: division(),
          games: non_neg_integer(),
          updated: non_neg_integer(),
          scope: :full | :incremental
        }
  def refresh(division, opts \\ []) when division in @divisions do
    from = Keyword.get(opts, :from)

    {from, seed} =
      cond do
        is_nil(from) ->
          {nil, %{}}

        unrated_before?(division, from) ->
          Logger.info(
            "[Ratings] unrated history before boundary; refreshing division #{division} fully"
          )

          {nil, %{}}

        true ->
          {from, last_ratings_before(division, from)}
      end

    games = games_after(division, from)
    {:ok, updated} = Repo.transaction(fn -> refresh_walk(games, seed) end)

    %{
      division: division,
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

  defp games_after(division, from) do
    query =
      from(g in Game,
        where: g.player_count == ^division,
        order_by: [asc: g.played_at, asc: g.id],
        preload: [scores: []]
      )

    query = if(from, do: from([g] in query, where: g.played_at >= ^from), else: query)
    Repo.all(query)
  end

  defp unrated_before?(division, %DateTime{} = from) do
    from(s in Score,
      join: g in assoc(s, :game),
      where: g.player_count == ^division and g.played_at < ^from and is_nil(s.skill_mu)
    )
    |> Repo.exists?()
  end

  @doc """
  Each player's most recent rating strictly before `before` in `division`,
  falling back to `default_rating/0` for unrated or absent players.

  Options:

  * `:game_id` - when rating a just-inserted game sharing its
    `played_at` with older games, exclude same-timestamp games with
    greater ids (only smaller ids are "prior").
  * `:player_ids` - restrict the scan to the relevant players.
  """
  @spec last_ratings_before(division(), DateTime.t(), Keyword.t()) ::
          %{pos_integer() => rating()}
  def last_ratings_before(division, %DateTime{} = before, opts \\ []) do
    game_id = Keyword.get(opts, :game_id)
    player_ids = Keyword.get(opts, :player_ids)

    query =
      from(s in Score,
        join: g in assoc(s, :game),
        where: g.player_count == ^division,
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
  a division refresh when any participant has later games (backfill).

  Returns the game with reloaded scores.
  """
  @spec rate_and_stamp_new_game(Game.t()) :: Game.t()
  def rate_and_stamp_new_game(%Game{} = game) do
    division = game.player_count
    player_ids = Enum.map(game.scores, & &1.player_id)

    priors =
      last_ratings_before(division, game.played_at, game_id: game.id, player_ids: player_ids)

    for {score, {mu, sigma}} <- rate_game(priors, game.scores) do
      score |> Ecto.Changeset.change(skill_mu: mu, skill_sigma: sigma) |> Repo.update!()
    end

    if later_games?(division, game, player_ids) do
      {:ok, _job} = RefreshWorker.schedule(division, game.played_at)
    end

    Repo.preload(game, [scores: [:player]], force: true)
  end

  defp later_games?(division, %Game{} = game, player_ids) do
    from(s in Score,
      join: g in assoc(s, :game),
      where: g.player_count == ^division and s.player_id in ^player_ids,
      where:
        g.played_at > ^game.played_at or
          (g.played_at == ^game.played_at and g.id > ^game.id)
    )
    |> Repo.exists?()
  end

  @doc """
  Schedules one bounded refresh per division from a
  `%{division => earliest inserted played_at}` map, returning the divisions
  enqueued. `dry_run: true` schedules nothing.
  """
  @spec enqueue_refreshes(%{division() => DateTime.t()}, Keyword.t()) :: [division()]
  def enqueue_refreshes(bounds, opts \\ []) do
    if Keyword.get(opts, :dry_run, false) do
      []
    else
      for {division, from} <- bounds do
        {:ok, _job} = RefreshWorker.schedule(division, from)
        division
      end
      |> Enum.sort()
    end
  end

  @doc "The player's latest division rating, or `default_rating/0`."
  @spec current_rating(pos_integer(), division()) :: rating()
  def current_rating(player_id, division) when division in @divisions do
    result =
      from(s in Score,
        join: g in assoc(s, :game),
        where: s.player_id == ^player_id and g.player_count == ^division,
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
  player id. Players with no rated game in the division are **absent**
  (untracked), unlike `current_rating/2` which defaults; walks past
  unrated newest rows so a pending refresh degrades gracefully.

  Options:

  * `:leaderboard_id` - restrict the walk to games on one leaderboard,
    yielding each player's rating **as of their last game on that board**
    (the chain itself remains global per division).
  """
  @spec current_ratings([pos_integer()], division(), Keyword.t()) ::
          %{pos_integer() => rating()}
  def current_ratings(player_ids, division, opts \\ []) when division in @divisions do
    leaderboard_id = Keyword.get(opts, :leaderboard_id)

    query =
      from(s in Score,
        join: g in assoc(s, :game),
        where: s.player_id in ^player_ids and g.player_count == ^division,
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
  The player's rated games in `division`, oldest first, each with the
  rating `:before` and `:after` the game - the per-game change data for
  history displays. Unrated rows (incomplete chain) are omitted.
  """
  @spec rating_history(pos_integer(), division()) :: [map()]
  def rating_history(player_id, division) when division in @divisions do
    rows =
      from(s in Score,
        join: g in assoc(s, :game),
        where: s.player_id == ^player_id and g.player_count == ^division,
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
