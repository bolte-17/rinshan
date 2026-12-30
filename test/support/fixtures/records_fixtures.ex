defmodule Rinshan.RecordsFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Rinshan.Records` context.
  """

  @doc """
  Generate a game.
  """
  def game_fixture(attrs \\ %{}) do
    {:ok, game} =
      attrs
      |> Enum.into(%{
        leftover_points: 42,
        played_at: ~U[2026-03-05 04:15:00Z],
        player_count: 42,
        rounds: 42
      })
      |> Rinshan.Records.create_game()

    game
  end

  @doc """
  Generate a player.
  """
  def player_fixture(attrs \\ %{}) do
    {:ok, player} =
      attrs
      |> Enum.into(%{
        discord_id: "some discord_id",
        discord_uid: 42,
        name: "some name",
        paid_through: ~D[2026-03-05]
      })
      |> Rinshan.Records.create_player()

    player
  end

  @doc """
  Generate a ruleset.
  """
  def ruleset_fixture(attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        name: "Default Ruleset",
        base_ruleset: :mjs,
        starting_score_3p: 35000,
        target_score_3p: 35000,
        uma_3p: [12, 0, -12],
        starting_score_4p: 25000,
        target_score_4p: 25000,
        uma_4p: [12, 4, -4, -12],
        leftovers: :lost,
        tiebreaker: :split_uma,
        variations: %{}
      })

    struct!(Rinshan.Records.Ruleset, attrs)
    |> Rinshan.Repo.insert!()
  end

  @doc """
  Generate a leaderboard.
  """
  def leaderboard_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)
    ruleset = Map.get(attrs, :ruleset) || ruleset_fixture()
    attrs = Map.delete(attrs, :ruleset)

    {:ok, leaderboard} =
      attrs
      |> Enum.into(%{
        name: "some name",
        ruleset_id: ruleset.id,
        sheets_id: "some sheets_id"
      })
      |> Rinshan.Records.create_leaderboard()

    Rinshan.Records.get_leaderboard!(leaderboard.id)
  end
end
