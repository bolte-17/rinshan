defmodule Rinshan.Records.Score do
  use Ecto.Schema
  import Ecto.Changeset

  schema "scores" do
    field :player_id, :integer
    field :game_id, :integer
    field :points, :integer
    field :chombo, :integer
    field :skill_mu, :float
    field :skill_sigma, :float

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(score, attrs) do
    score
    |> cast(attrs, [:player_id, :game_id, :points, :chombo, :skill_mu, :skill_sigma])
    |> validate_required([:player_id, :game_id, :points, :chombo, :skill_mu, :skill_sigma])
  end
end
