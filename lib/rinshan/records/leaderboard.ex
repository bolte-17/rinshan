defmodule Rinshan.Records.Leaderboard do
  use Ecto.Schema
  import Ecto.Changeset

  schema "leaderboards" do
    field :name, :string
    field :sheets_id, :string

    field :ruleset, Ecto.Enum, values: [:qcr_2026, :qcr_2025, :wrc_2025]
    field :type, Ecto.Enum, values: [:club, :friendly, :tournament]
    field :year, :integer

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(leaderboard, attrs) do
    leaderboard
    |> cast(attrs, [:name, :sheets_id, :ruleset])
    |> validate_required([:name, :ruleset])
  end
end
