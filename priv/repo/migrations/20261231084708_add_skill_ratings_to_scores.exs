defmodule Rinshan.Repo.Migrations.AddSkillRatingsToScores do
  use Ecto.Migration

  # Post-game OpenSkill state (mu, sigma) stamped on every score by
  # Rinshan.Records.Ratings; nullable means "not yet rated". The player's
  # rating before a game is the most recent rated score of the same
  # division in `played_at` order, so per-game deltas need no extra
  # columns.
  def change do
    alter table(:scores) do
      add :skill_mu, :float
      add :skill_sigma, :float
    end
  end
end
