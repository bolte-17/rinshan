defmodule Rinshan.Repo.Migrations.CreateScores do
  use Ecto.Migration

  def change do
    create table(:scores) do
      add :seat, :string
      add :points, :integer
      add :penalty, :integer
      add :rank, :integer
      add :uma, :integer
      add :plus_minus_x10, :integer
      add :player_id, references(:players, on_delete: :nothing)
      add :game_id, references(:games, on_delete: :nothing)

      timestamps(type: :utc_datetime)
    end

    create index(:scores, [:player_id])
    create index(:scores, [:game_id])
  end
end
