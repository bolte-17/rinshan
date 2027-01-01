defmodule Rinshan.Records.Score do
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "scores" do
    field :seat, Ecto.Enum, values: Rinshan.Records.Seat.all()
    field :points, :integer
    field :penalty, :integer
    field :rank, :integer
    field :uma, :integer
    field :plus_minus_tenths, :integer
    field :skill_mu, :float
    field :skill_sigma, :float

    belongs_to :player, Rinshan.Records.Player
    belongs_to :game, Rinshan.Records.Game

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(score, attrs) do
    score
    |> cast(attrs, [:seat, :points, :penalty, :rank, :uma, :plus_minus_tenths, :player_id])
    |> validate_required([:points, :penalty, :plus_minus_tenths])
  end
end
