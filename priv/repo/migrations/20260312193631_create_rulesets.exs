defmodule Rinshan.Repo.Migrations.CreateRulesets do
  use Ecto.Migration

  def change do
    create table(:rulesets) do
      add :name, :string, null: false

      add :base_ruleset, :string, null: false

      add :target_score_4p, :integer, null: false
      add :starting_score_4p, :integer, null: false
      add :uma_4p, {:array, :integer}, null: false

      add :starting_score_3p, :integer, null: false
      add :target_score_3p, :integer, null: false
      add :uma_3p, {:array, :integer}, null: false

      add :tiebreaker, :string, null: false
      add :leftovers, :string, null: false
      add :variations, :map

      timestamps(type: :utc_datetime)
    end
  end
end
