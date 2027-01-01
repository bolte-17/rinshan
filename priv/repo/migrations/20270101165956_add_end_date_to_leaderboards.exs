defmodule Rinshan.Repo.Migrations.AddEndDateToLeaderboards do
  use Ecto.Migration

  def up do
    alter table(:leaderboards) do
      add :end_date, :date
    end

    # Published 2027 club season end date (from the predecessor leaderboard page).
    execute(
      "UPDATE leaderboards SET end_date = DATE '2027-12-19' WHERE year = 2027 AND type = 'club'"
    )

    # Historical club seasons end on the date of their last game. `played_at` is a
    # naive UTC timestamp, so treat it as UTC before converting to America/New_York
    # (matching how game cards display dates).
    execute("""
    UPDATE leaderboards l
    SET end_date = sub.last_date
    FROM (
      SELECT leaderboard_id,
             ((max(played_at) AT TIME ZONE 'UTC') AT TIME ZONE 'America/New_York')::date AS last_date
      FROM games
      WHERE played_at IS NOT NULL
      GROUP BY leaderboard_id
    ) AS sub
    WHERE l.id = sub.leaderboard_id
      AND l.type = 'club'
      AND l.year < 2027
    """)
  end

  def down do
    alter table(:leaderboards) do
      remove :end_date
    end
  end
end
