defmodule Rinshan.Records do
  @moduledoc """
  The Records context.
  """

  import Ecto.Query, warn: false
  alias Rinshan.Repo

  alias Rinshan.Records.{Game, Leaderboard}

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

  alias Rinshan.Records.Player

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

  alias Rinshan.Records.Leaderboard

  @doc """
  Returns the list of leaderboards.

  ## Examples

      iex> list_leaderboards()
      [%Leaderboard{}, ...]

  """
  def list_leaderboards do
    Repo.all(from Leaderboard, preload: :ruleset, order_by: [desc: :year, asc: :type])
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
  def get_leaderboard!(id),
    do: Repo.get!(Leaderboard |> preload(:ruleset), id)

  def get_leaderboard_rankings(leaderboard, player_count \\ nil)

  def get_leaderboard_rankings(%Leaderboard{id: id}, player_count) do
    get_leaderboard_rankings(id, player_count)
  end

  def get_leaderboard_rankings(leaderboard_id, player_count) do
    Leaderboard.Query.players_ranked(leaderboard_id, player_count)
    |> Repo.all()
  end

  def get_leaderboard_games(%Leaderboard{} = leaderboard) do
    leaderboard
    |> Ecto.assoc(:games)
    |> order_by(desc: :played_at)
    |> preload(scores: [:player])
    |> limit(10)
    |> Repo.all()
  end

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
