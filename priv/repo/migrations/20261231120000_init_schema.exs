defmodule Rinshan.Repo.Migrations.InitSchema do
  use Ecto.Migration

  def up do
    create table(:players) do
      add :name, :string, null: false
      add :discord_id, :string
      add :discord_uid, :bigint
      add :paid_through, :date

      timestamps(type: :utc_datetime)
    end

    create unique_index(:players, [:discord_id], where: "discord_id IS NOT NULL")
    create unique_index(:players, [:discord_uid], where: "discord_uid IS NOT NULL")

    create table(:leaderboards) do
      add :name, :string, null: false
      add :sheets_id, :string
      add :type, :string
      add :year, :integer
      add :ruleset, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:leaderboards, [:name])

    create table(:games) do
      add :player_count, :integer, null: false
      add :rounds, :integer, null: false
      add :leftover_points, :integer, null: false, default: 0
      add :played_at, :utc_datetime
      add :leaderboard_id, references(:leaderboards, on_delete: :restrict)

      timestamps(type: :utc_datetime)
    end

    create table(:scores) do
      add :seat, :string
      add :points, :integer
      add :penalty, :integer
      add :rank, :integer
      add :uma, :integer
      add :plus_minus_tenths, :integer
      add :skill_mu, :float
      add :skill_sigma, :float
      add :player_id, references(:players, on_delete: :nothing)
      add :game_id, references(:games, on_delete: :nothing)

      timestamps(type: :utc_datetime)
    end

    create index(:scores, [:player_id])
    create index(:scores, [:game_id])

    Oban.Migration.up()
  end

  def down do
    Oban.Migration.down(version: 1)

    drop table(:scores)
    drop table(:games)
    drop table(:leaderboards)
    drop table(:players)
  end
end
