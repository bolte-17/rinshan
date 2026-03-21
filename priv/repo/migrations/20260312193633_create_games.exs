defmodule Rinshan.Repo.Migrations.CreateGames do
  use Ecto.Migration

  def change do
    create table(:games) do
      add :player_count, :integer, null: false
      add :rounds, :integer, null: false
      add :leftover_points, :integer, null: false, default: 0
      add :played_at, :utc_datetime
      add :leaderboard_id, references(:leaderboards, on_delete: :restrict)

      timestamps(type: :utc_datetime)
    end
  end
end
