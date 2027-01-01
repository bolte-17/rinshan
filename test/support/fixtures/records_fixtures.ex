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
        player_count: 4,
        rounds: 2
      })
      |> Rinshan.Records.create_game()

    game
  end

  @doc """
  Generate a player.

  Identity fields default to unique values (matching the partial unique
  indexes on `discord_id`/`discord_uid`), so a test can call this several
  times without overriding anything.
  """
  def player_fixture(attrs \\ %{}) do
    n = System.unique_integer([:positive, :monotonic])

    {:ok, player} =
      attrs
      |> Enum.into(%{
        discord_id: "player-#{n}",
        discord_uid: 4_000_000 + n,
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
    n = System.unique_integer([:positive])

    {:ok, leaderboard} =
      attrs
      |> Enum.into(%{
        name: "leaderboard-#{n}",
        ruleset: :qcr_2026,
        sheets_id: "sheets-#{n}"
      })
      |> Rinshan.Records.create_leaderboard()

    leaderboard
  end
end
