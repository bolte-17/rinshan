defmodule Rinshan.Repo.Migrations.ChangeDiscordUidToBigint do
  use Ecto.Migration

  def change do
    alter table(:players) do
      modify :discord_uid, :bigint
    end
  end
end
