defmodule Rinshan.Records do
  @moduledoc """
  The Records context.
  """

  import Ecto.Query, warn: false
  alias Rinshan.Repo

  alias Rinshan.Records.{Game, Leaderboard, Ratings}

  @doc """
  Returns the list of games.

  ## Examples

      iex> list_games()
      [%Game{}, ...]

  """
  def list_games do
    Game
    |> preload(leaderboard: [], scores: [:player])
    |> Repo.all()
  end

  def recent_games do
    Game
    |> preload(leaderboard: [], scores: [:player])
    |> order_by(desc: :played_at)
    |> Repo.all()
  end

  @doc """
  Gets a single game.

  Raises `Ecto.NoResultsError` if the Game does not exist.

  ## Examples

      iex> get_game!(123)
      %Game{}

      iex> get_game!(456)
      ** (Ecto.NoResultsError)

  """
  def get_game!(id), do: Repo.get!(Game, id)

  def create_game(attrs \\ %{})

  def create_game(%Leaderboard{} = leaderboard) do
    create_game(leaderboard, %{})
  end

  def create_game(attrs) when is_map(attrs) and not is_struct(attrs, Leaderboard) do
    %Game{}
    |> Game.changeset(attrs)
    |> Repo.insert()
  end

  def create_game(%Leaderboard{} = leaderboard, attrs) when is_map(attrs) do
    leaderboard
    |> Ecto.build_assoc(:games)
    |> Game.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a game.

  ## Examples

      iex> update_game(game, %{field: new_value})
      {:ok, %Game{}}

      iex> update_game(game, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_game(%Game{} = game, attrs) do
    game
    |> Game.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a game.

  ## Examples

      iex> delete_game(game)
      {:ok, %Game{}}

      iex> delete_game(game)
      {:error, %Ecto.Changeset{}}

  """
  def delete_game(%Game{} = game) do
    Repo.delete(game)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking game changes.

  ## Examples

      iex> change_game(game)
      %Ecto.Changeset{data: %Game{}}

  """
  def change_game(%Game{} = game, attrs \\ %{}) do
    Game.changeset(game, attrs)
  end

  alias Rinshan.Records.{Player, Score}

  @doc """
  Returns the list of players.

  ## Examples

      iex> list_players()
      [%Player{}, ...]

  """
  def list_players do
    Repo.all(Player)
  end

  @doc """
  Gets a single player.

  Raises `Ecto.NoResultsError` if the Player does not exist.

  ## Examples

      iex> get_player!(123)
      %Player{}

      iex> get_player!(456)
      ** (Ecto.NoResultsError)

  """
  def get_player!(id), do: Repo.get!(Player, id)

  @doc "Gets a single player, returning `nil` when the id does not exist."
  def get_player(id), do: Repo.get(Player, id)

  @doc """
  Resolves the player behind a Discord OAuth identity (see `Rinshan.Discord`).

  Matches `discord_uid` first; the snowflake is stable across renames. Only
  when no row carries it, falls back to the handle against `discord_id` --
  restricted to rows that have no `discord_uid` yet, mirroring the game
  import rules -- and backfills the snowflake into that row, so every
  successful login permanently uid-pins one player. Handles are compared
  after trim + downcase since registry values are bare lowercase usernames.

  Returns `{:error, :not_found}` when neither step matches; callers must not
  create players from failed logins.
  """
  def authenticate_player(discord_uid, username)
      when is_integer(discord_uid) and is_binary(username) do
    case Repo.get_by(Player, discord_uid: discord_uid) do
      %Player{} = player ->
        {:ok, player}

      nil ->
        handle = username |> String.trim() |> String.downcase()

        case Repo.one(
               from p in Player,
                 where: is_nil(p.discord_uid) and p.discord_id == ^handle,
                 limit: 1
             ) do
          nil -> {:error, :not_found}
          player -> claim_uid(player, discord_uid)
        end
    end
  end

  defp claim_uid(%Player{} = player, discord_uid) do
    case player |> Ecto.Changeset.change(discord_uid: discord_uid) |> Repo.update() do
      {:ok, player} ->
        {:ok, player}

      {:error, _changeset} ->
        # A concurrent login claimed the backfill (or the uid already lives
        # on another row); the snowflake is authoritative either way.
        case Repo.get_by(Player, discord_uid: discord_uid) do
          nil -> {:error, :not_found}
          player -> {:ok, player}
        end
    end
  end

  @doc """
  Whether a player is a club admin, per the `:club_admin_uids` snowflake
  list (set from `CLUB_ADMIN_DISCORD_UIDS`; see `docs/secrets.md`).

  This is the single choke point for admin status: all authorization gates
  go through it, so switching the source (e.g. to a column) later touches
  only this function. Rows without a backfilled snowflake are never admins;
  first Discord sign-in resolves that.
  """
  def admin?(%Player{discord_uid: uid}) when is_integer(uid) do
    uid in Application.fetch_env!(:rinshan, :club_admin_uids)
  end

  def admin?(_player_or_nil), do: false

  @doc """
  Creates a player.

  ## Examples

      iex> create_player(%{field: value})
      {:ok, %Player{}}

      iex> create_player(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_player(attrs) do
    %Player{}
    |> Player.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a player.

  ## Examples

      iex> update_player(player, %{field: new_value})
      {:ok, %Player{}}

      iex> update_player(player, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_player(%Player{} = player, attrs) do
    player
    |> Player.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Overwrites a player's self-editable display name.

  Returns `{:error, %Ecto.Changeset{}}` when the trimmed name is blank or
  outside `Rinshan.Records.Player`'s length bounds. No name history is kept:
  the snowflake, not the name, is the logical identity, and duplicate
  display names are a human reconciliation problem rather than a schema one.
  """
  def rename_player(%Player{} = player, attrs) do
    player
    |> Player.name_changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a player.

  ## Examples

      iex> delete_player(player)
      {:ok, %Player{}}

      iex> delete_player(player)
      {:error, %Ecto.Changeset{}}

  """
  def delete_player(%Player{} = player) do
    Repo.delete(player)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking player changes.

  ## Examples

      iex> change_player(player)
      %Ecto.Changeset{data: %Player{}}

  """
  def change_player(%Player{} = player, attrs \\ %{}) do
    Player.changeset(player, attrs)
  end

  @doc """
  Aggregate game stats for a player at a given table size (`3` or `4`).

  `hanchan` is `sum(rounds) / 2`, `avg_score` is mean plus/minus per hanchan
  (`sum(plus_minus_tenths) / 10 / hanchan`, `nil` when undefined), and
  `placements` maps rank (`1`–`4`) to the number of games at that rank.
  """
  def get_player_table_stats(player_id, player_count) when player_count in [3, 4] do
    row =
      from(s in Score,
        join: g in assoc(s, :game),
        where: s.player_id == ^player_id and g.player_count == ^player_count,
        select: %{
          games: count(s.id),
          rounds: coalesce(sum(g.rounds), 0),
          plus_minus_tenths: coalesce(sum(s.plus_minus_tenths), 0),
          place_1: coalesce(sum(fragment("CASE WHEN ? = 1 THEN 1 ELSE 0 END", s.rank)), 0),
          place_2: coalesce(sum(fragment("CASE WHEN ? = 2 THEN 1 ELSE 0 END", s.rank)), 0),
          place_3: coalesce(sum(fragment("CASE WHEN ? = 3 THEN 1 ELSE 0 END", s.rank)), 0),
          place_4: coalesce(sum(fragment("CASE WHEN ? = 4 THEN 1 ELSE 0 END", s.rank)), 0)
        }
      )
      |> Repo.one()

    hanchan = row.rounds / 2.0
    score = row.plus_minus_tenths / 10.0

    %{
      games: row.games,
      hanchan: hanchan,
      avg_score: if(hanchan > 0, do: score / hanchan, else: nil),
      placements: %{1 => row.place_1, 2 => row.place_2, 3 => row.place_3, 4 => row.place_4}
    }
  end

  @doc """
  The player's standings on their most recent leaderboard (newest `year`
  first, club before friendly before tournament, then most recently played),
  for each table size they played there.

  Returns `nil` when the player has no leaderboard games. Otherwise:

      %{
        leaderboard: %Leaderboard{},
        boards: %{pos_integer() => %{rank: pos_integer(), score: float(), hanchan: float()}}
      }

  `boards` is keyed by `player_count`; `rank` places the player among all
  players with games on that board at that size by total score, `score` is
  total plus/minus in points, and `hanchan` is `sum(rounds) / 2`.
  """
  def get_player_leaderboard_snapshot(player_id) do
    with %Leaderboard{} = leaderboard <- latest_player_leaderboard(player_id) do
      %{leaderboard: leaderboard, boards: player_board_standings(player_id, leaderboard.id)}
    end
  end

  defp latest_player_leaderboard(player_id) do
    type_order = %{club: 0, friendly: 1, tournament: 2}

    from(g in Game,
      join: s in assoc(g, :scores),
      join: lb in assoc(g, :leaderboard),
      where: s.player_id == ^player_id,
      group_by: lb.id,
      select: %{leaderboard: lb, last_played: max(g.played_at)}
    )
    |> Repo.all()
    |> Enum.min_by(
      fn %{leaderboard: lb, last_played: played_at} ->
        {-(lb.year || 0), type_order[lb.type] || 3, -DateTime.to_unix(played_at)}
      end,
      fn -> nil end
    )
    |> case do
      nil -> nil
      %{leaderboard: lb} -> lb
    end
  end

  defp player_board_standings(player_id, leaderboard_id) do
    per_player =
      from(s in Score,
        join: g in assoc(s, :game),
        where: g.leaderboard_id == ^leaderboard_id,
        group_by: [g.player_count, s.player_id],
        select: %{
          player_count: g.player_count,
          player_id: s.player_id,
          score: sum(s.plus_minus_tenths) / 10.0,
          hanchan: sum(g.rounds) / 2.0,
          rank:
            rank()
            |> over(partition_by: g.player_count, order_by: [desc: sum(s.plus_minus_tenths)])
        }
      )

    from(row in subquery(per_player),
      where: row.player_id == ^player_id,
      select: {row.player_count, row.rank, row.score, row.hanchan}
    )
    |> Repo.all()
    |> Map.new(fn {player_count, rank, score, hanchan} ->
      {player_count, %{rank: rank, score: score, hanchan: hanchan}}
    end)
  end

  @doc """
  Most recent games played by a player, newest first (`played_at`, `id` desc),
  with `:leaderboard` and `scores: [:player]` preloaded.

  Options:
  * `:player_count` - restrict to `3` (sanma) or `4` (yonma); `nil` means all
  * `:limit` - maximum games to return (default `20`)
  """
  def list_player_games(player_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 20)
    player_count = Keyword.get(opts, :player_count)

    query =
      from(g in Game,
        join: s in Score,
        on: s.game_id == g.id and s.player_id == ^player_id,
        order_by: [desc: g.played_at, desc: g.id],
        limit: ^limit
      )

    query =
      if player_count in [3, 4] do
        from([g, s] in query, where: g.player_count == ^player_count)
      else
        query
      end

    query
    |> preload([g], [:leaderboard, scores: [:player]])
    |> Repo.all()
  end

  alias Rinshan.Records.Leaderboard

  @doc """
  Returns the list of leaderboards.

  ## Examples

      iex> list_leaderboards()
      [%Leaderboard{}, ...]

  """
  def list_leaderboards do
    Repo.all(from Leaderboard, order_by: [desc: :year, asc: :type])
  end

  @doc """
  The most recent leaderboard that has at least one game recorded (newest
  `year` first, club before friendly before tournament), or `nil` when no
  board has data yet.
  """
  def latest_active_leaderboard do
    Repo.one(
      from l in Leaderboard,
        join: g in assoc(l, :games),
        distinct: true,
        order_by: [desc: l.year, asc: l.type],
        limit: 1
    )
  end

  @doc """
  Gets a single leaderboard.

  Raises `Ecto.NoResultsError` if the Leaderboard does not exist.

  ## Examples

      iex> get_leaderboard!(123)
      %Leaderboard{}

      iex> get_leaderboard!(456)
      ** (Ecto.NoResultsError)

  """
  def get_leaderboard!(id), do: Repo.get!(Leaderboard, id)

  def get_leaderboard_rankings(leaderboard, player_count \\ nil)

  def get_leaderboard_rankings(nil, _player_count), do: []

  def get_leaderboard_rankings(%Leaderboard{id: id, year: year}, player_count) do
    do_get_leaderboard_rankings(id, year, player_count)
  end

  def get_leaderboard_rankings(leaderboard_id, player_count) do
    %Leaderboard{year: year} = get_leaderboard!(leaderboard_id)
    do_get_leaderboard_rankings(leaderboard_id, year, player_count)
  end

  defp do_get_leaderboard_rankings(leaderboard_id, year, player_count) do
    leaderboard_id
    |> Leaderboard.Query.players_ranked(player_count)
    |> Repo.all()
    |> attach_ratings(leaderboard_id, player_count)
    |> attach_year_deltas(year, player_count)
  end

  # Change in ordinal rating between the player's last game on this board and
  # their rating entering the board's year (last rated game before Jan 1).
  defp attach_year_deltas(rows, year, player_count)
       when is_integer(year) and player_count in [3, 4] do
    cutoff = DateTime.new!(Date.new!(year, 1, 1), ~T[00:00:00], "Etc/UTC")

    baseline_points =
      rows
      |> Enum.map(& &1.id)
      |> Ratings.ratings_before(player_count, cutoff)
      |> Map.new(fn {player_id, rating} -> {player_id, Ratings.ordinal_points(rating)} end)

    Enum.map(rows, fn row ->
      base = Map.get(baseline_points, row.id)

      delta =
        if row.rating && base do
          Ratings.ordinal_points(row.rating) - base
        end

      %{row | rating_delta: delta}
    end)
  end

  defp attach_year_deltas(rows, _year, _player_count), do: rows

  # A player's rating is global per table size, but the board's table shows each
  # player's rating frozen at their last game *on that leaderboard*.
  defp attach_ratings(rows, leaderboard_id, player_count) when player_count in [3, 4] do
    ratings =
      Ratings.current_ratings(Enum.map(rows, & &1.id), player_count,
        leaderboard_id: leaderboard_id
      )

    Enum.map(rows, &Map.put(&1, :rating, Map.get(ratings, &1.id)))
  end

  defp attach_ratings(rows, _leaderboard_id, _player_count), do: rows

  @doc """
  Most recent games recorded on a leaderboard (newest first, capped at 10).

  Option `:player_count` restricts to one table size (3 or 4), matching the
  leaderboard page's yonma/sanma toggle.
  """
  def get_leaderboard_games(%Leaderboard{} = leaderboard, opts \\ []) do
    player_count = Keyword.get(opts, :player_count)

    query =
      leaderboard
      |> Ecto.assoc(:games)
      |> then(fn q ->
        if player_count, do: where(q, [g], g.player_count == ^player_count), else: q
      end)

    query
    |> order_by(desc: :played_at)
    |> preload(scores: [:player])
    |> limit(10)
    |> Repo.all()
  end

  @doc """
  Returns a leaderboard by its URL slug (derived from `name` via `Recase.to_kebab/1`).

  Returns `nil` if no leaderboard matches.
  """
  def get_leaderboard_by_slug(slug) when is_binary(slug) do
    Leaderboard
    |> Repo.all()
    |> Enum.find(&(Recase.to_kebab(&1.name) == slug))
  end

  @record_game_player_retries 3

  @doc """
  Records a game with its scores on a leaderboard.

  Each score in `"scores"` (or `:scores`) must include a `"player"` map with
  `discord_uid` and/or `discord_id` (and optionally `name`). Players are matched
  by `discord_uid` first; when a `discord_uid` is supplied but not found,
  `discord_id` only matches players without a `discord_uid` yet. Missing players
  are created; existing players are never backfilled. If another request creates
  a player concurrently, unique-constraint conflicts are retried by reusing the
  now-existing player.

  Score values (`points`, `penalty`, `rank`, `uma`, `plus_minus_tenths`) are
  persisted as given by the caller, and `plus_minus_tenths` is required.

  OpenSkill ratings (`skill_mu`/`skill_sigma`) are derived, not caller data:
  the game is rated inside this transaction via
  `Rinshan.Records.Ratings.rate_and_stamp_new_game/1`, and a rating refresh
  job is scheduled when it lands before later games. Pass `skip_ratings: true`
  for bulk imports that will trigger their own bounded refresh instead
  (see `Rinshan.Records.Sheets.Import`).

  Returns `{:ok, %Game{}}` with `scores` (and their `player`) preloaded, or
  `{:error, %Ecto.Changeset{}}`.
  """
  def record_game(%Leaderboard{} = leaderboard, attrs, opts \\ []) when is_map(attrs) do
    attrs = stringify_keys(attrs)
    scores_params = Map.get(attrs, "scores")

    if is_list(scores_params) and scores_params != [] do
      game_attrs =
        attrs
        |> Map.take(["played_at", "rounds", "leftover_points"])
        |> Map.put("player_count", Map.get(attrs, "player_count") || length(scores_params))
        |> Map.put_new("leftover_points", 0)

      run_record_game(leaderboard, game_attrs, scores_params, @record_game_player_retries, opts)
    else
      changeset =
        leaderboard
        |> Ecto.build_assoc(:games)
        |> Game.changeset(%{})
        |> Ecto.Changeset.add_error(:scores, "can't be blank")

      {:error, changeset}
    end
  end

  # A failed unique-constraint insert aborts the current Postgres transaction,
  # so refetching existing players requires a fresh transaction after rollback.
  defp run_record_game(leaderboard, game_attrs, scores_params, retries_left, opts) do
    case do_record_game(leaderboard, game_attrs, scores_params, opts) do
      {:error, %Ecto.Changeset{data: %Player{}} = changeset} ->
        if retries_left > 0 and unique_player_conflict?(changeset) and
             conflicting_player_exists?(changeset) do
          run_record_game(leaderboard, game_attrs, scores_params, retries_left - 1, opts)
        else
          {:error, changeset}
        end

      result ->
        result
    end
  end

  defp do_record_game(leaderboard, game_attrs, scores_params, opts) do
    rate? = not Keyword.get(opts, :skip_ratings, false)

    Repo.transaction(fn ->
      with {:ok, score_attrs} <- build_score_attrs(scores_params),
           {:ok, game} <-
             leaderboard
             |> Ecto.build_assoc(:games)
             |> Game.changeset(Map.put(game_attrs, "scores", score_attrs))
             |> Repo.insert() do
        game = Repo.preload(game, scores: [:player])
        if rate?, do: Ratings.rate_and_stamp_new_game(game), else: game
      else
        {:error, %Ecto.Changeset{} = changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  defp unique_player_conflict?(changeset) do
    Enum.any?([:discord_uid, :discord_id], fn field ->
      Enum.any?(Keyword.get_values(changeset.errors, field), fn {_message, opts} ->
        opts[:constraint] == :unique
      end)
    end)
  end

  defp conflicting_player_exists?(changeset) do
    uid = Ecto.Changeset.get_field(changeset, :discord_uid)
    discord_id = Ecto.Changeset.get_field(changeset, :discord_id)

    (is_integer(uid) and not is_nil(Repo.get_by(Player, discord_uid: uid))) or
      not is_nil(find_player_by_tag(discord_id, is_integer(uid)))
  end

  defp build_score_attrs(scores_params) do
    scores_params
    |> Enum.reduce_while({:ok, []}, fn score_params, {:ok, acc} ->
      if is_map(score_params) do
        score_params = stringify_keys(score_params)
        player_params = score_params["player"]

        if is_map(player_params) do
          case find_or_create_player(player_params) do
            {:ok, player} ->
              attrs =
                score_params
                |> Map.take(["seat", "points", "penalty", "rank", "uma", "plus_minus_tenths"])
                |> Map.put_new("penalty", 0)
                |> Map.put("player_id", player.id)

              {:cont, {:ok, [attrs | acc]}}

            {:error, changeset} ->
              {:halt, {:error, changeset}}
          end
        else
          {:halt, {:error, player_params_error()}}
        end
      else
        {:halt, {:error, player_params_error()}}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp find_or_create_player(attrs) do
    attrs = stringify_keys(attrs)
    uid = normalize_uid(attrs["discord_uid"])
    discord_id = normalize_string(attrs["discord_id"])
    name = normalize_string(attrs["name"])

    player =
      if is_integer(uid) do
        Repo.get_by(Player, discord_uid: uid) || find_player_by_tag(discord_id, true)
      else
        find_player_by_tag(discord_id, false)
      end

    case player do
      %Player{} = player -> {:ok, player}
      nil -> insert_discord_player(discord_id, uid, name)
    end
  end

  defp find_player_by_tag(discord_id, unlinked_only?) when is_binary(discord_id) do
    query =
      if unlinked_only? do
        from p in Player, where: p.discord_id == ^discord_id and is_nil(p.discord_uid)
      else
        from p in Player, where: p.discord_id == ^discord_id
      end

    Repo.one(query)
  end

  defp find_player_by_tag(_, _unlinked_only?), do: nil

  defp insert_discord_player(discord_id, uid, _name)
       when is_nil(discord_id) and is_nil(uid) do
    {:error, player_params_error()}
  end

  defp insert_discord_player(discord_id, uid, name) do
    attrs =
      %{}
      |> Map.put("name", name || discord_id || "discord:#{uid}")
      |> put_if_present("discord_id", discord_id)
      |> put_if_present("discord_uid", uid)

    %Player{}
    |> Player.changeset(attrs)
    |> Repo.insert()
  end

  defp player_params_error do
    Ecto.Changeset.change(%Player{})
    |> Ecto.Changeset.add_error(:discord_uid, "or discord_id is required")
  end

  defp stringify_keys(map) do
    Map.new(map, fn {key, value} -> {to_string(key), value} end)
  end

  defp normalize_string(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_string(_), do: nil

  defp normalize_uid(value) when is_integer(value), do: value

  defp normalize_uid(value) when is_binary(value) do
    case normalize_string(value) do
      nil ->
        nil

      trimmed ->
        case Integer.parse(trimmed) do
          {parsed, ""} -> parsed
          _ -> trimmed
        end
    end
  end

  defp normalize_uid(value), do: value

  defp put_if_present(map, _key, nil), do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  @doc """
  Creates a leaderboard.

  ## Examples

      iex> create_leaderboard(%{field: value})
      {:ok, %Leaderboard{}}

      iex> create_leaderboard(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_leaderboard(attrs) do
    %Leaderboard{}
    |> Leaderboard.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a leaderboard.

  ## Examples

      iex> update_leaderboard(leaderboard, %{field: new_value})
      {:ok, %Leaderboard{}}

      iex> update_leaderboard(leaderboard, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_leaderboard(%Leaderboard{} = leaderboard, attrs) do
    leaderboard
    |> Leaderboard.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a leaderboard.

  ## Examples

      iex> delete_leaderboard(leaderboard)
      {:ok, %Leaderboard{}}

      iex> delete_leaderboard(leaderboard)
      {:error, %Ecto.Changeset{}}

  """
  def delete_leaderboard(%Leaderboard{} = leaderboard) do
    Repo.delete(leaderboard)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking leaderboard changes.

  ## Examples

      iex> change_leaderboard(leaderboard)
      %Ecto.Changeset{data: %Leaderboard{}}

  """
  def change_leaderboard(%Leaderboard{} = leaderboard, attrs \\ %{}) do
    Leaderboard.changeset(leaderboard, attrs)
  end
end
