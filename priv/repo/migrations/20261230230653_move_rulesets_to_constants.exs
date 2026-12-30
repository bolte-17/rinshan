defmodule Rinshan.Repo.Migrations.MoveRulesetsToConstants do
  use Ecto.Migration

  def up do
    alter table(:leaderboards) do
      add :ruleset, :string
    end

    execute """
    UPDATE leaderboards
    SET ruleset = CASE rulesets.name
      WHEN 'QCR 2026' THEN 'qcr_2026'
      WHEN 'QCR 2025' THEN 'qcr_2025'
    END
    FROM rulesets
    WHERE leaderboards.ruleset_id = rulesets.id
    """

    alter table(:leaderboards) do
      modify :ruleset, :string, null: false
      remove :ruleset_id
    end

    drop table(:rulesets)
  end

  def down do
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

    execute """
    INSERT INTO rulesets (
      name, base_ruleset,
      starting_score_3p, target_score_3p, uma_3p,
      starting_score_4p, target_score_4p, uma_4p,
      tiebreaker, leftovers, variations, inserted_at, updated_at
    ) VALUES
      (
        'QCR 2026', 'mjs',
        35000, 35000, '{12,0,-12}',
        25000, 25000, '{12,4,-4,-12}',
        'split_uma', 'lost',
        '{"abortive_draws": "off", "rounded_up_mangan": "on", "agariyame_and_tenpaiyame": "off", "south_west_extension": "off", "kansai_chiitoi": "on", "local_yaku": ["shiiaruraotai", "open_riichi"]}',
        NOW(), NOW()
      ),
      (
        'QCR 2025', 'mjs',
        35000, 35000, '{8,0,-8}',
        25000, 25000, '{8,3,-3,-8}',
        'headbump', 'lost',
        '{"abortive_draws": "off", "rounded_up_mangan": "on", "agariyame_and_tenpaiyame": "off", "south_west_extension": "off"}',
        NOW(), NOW()
      )
    """

    alter table(:leaderboards) do
      add :ruleset_id, references(:rulesets, on_delete: :restrict)
    end

    execute """
    UPDATE leaderboards
    SET ruleset_id = rulesets.id
    FROM rulesets
    WHERE rulesets.name = CASE leaderboards.ruleset
      WHEN 'qcr_2026' THEN 'QCR 2026'
      WHEN 'qcr_2025' THEN 'QCR 2025'
    END
    """

    alter table(:leaderboards) do
      modify :ruleset_id, :bigint, null: false
      remove :ruleset
    end
  end
end
