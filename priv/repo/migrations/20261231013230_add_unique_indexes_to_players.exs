defmodule Rinshan.Repo.Migrations.AddUniqueIndexesToPlayers do
  use Ecto.Migration

  def change do
    create unique_index(:players, [:discord_id], where: "discord_id IS NOT NULL")
    create unique_index(:players, [:discord_uid], where: "discord_uid IS NOT NULL")
  end
end
