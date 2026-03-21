defmodule Rinshan.Repo.Migrations.CreateLeaderboards do
  use Ecto.Migration

  def change do
    create table(:leaderboards) do
      add :name, :string, null: false
      add :sheets_id, :string
      add :type, :string
      add :year, :integer

      add :ruleset_id, references(:rulesets, on_delete: :restrict), null: false

      timestamps(type: :utc_datetime)
    end
  end
end
