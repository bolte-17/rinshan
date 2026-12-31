defmodule Rinshan.Records.Player do
  use Ecto.Schema
  import Ecto.Changeset

  alias Rinshan.Records.{Score, Game}

  schema "players" do
    field :name, :string
    field :discord_id, :string
    field :discord_uid, :id
    field :paid_through, :date

    has_many :scores, Score
    many_to_many :games, Game, join_through: Score

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(player, attrs) do
    player
    |> cast(attrs, [:name, :discord_id, :discord_uid, :paid_through])
    |> validate_required([:name])
    |> unique_constraint(:discord_id)
    |> unique_constraint(:discord_uid)
  end
end
