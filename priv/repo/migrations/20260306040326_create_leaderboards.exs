defmodule Rinshan.Repo.Migrations.CreateLeaderboards do
  use Ecto.Migration

  def change do
    create table(:leaderboards) do
      add :name, :string
      add :sheets_id, :string
      add :ruleset, :string
      add :type, :string
      add :year, :integer

      timestamps(type: :utc_datetime)
    end
  end
end
