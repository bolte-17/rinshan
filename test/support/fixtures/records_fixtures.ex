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
  Generate a leaderboard.
  """
  def leaderboard_fixture(attrs \\ %{}) do
    {:ok, leaderboard} =
      attrs
      |> Enum.into(%{
        name: "some name",
        ruleset: :qcr_2026,
        sheets_id: "some sheets_id"
      })
      |> Rinshan.Records.create_leaderboard()

    leaderboard
  end
end
