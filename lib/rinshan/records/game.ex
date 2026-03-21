defmodule Rinshan.Records.Game do
  use Ecto.Schema
  import Ecto.Changeset
  alias Rinshan.Records.{Score, Player, Leaderboard}

  schema "games" do
    field :player_count, :integer
    field :rounds, :integer
    field :leftover_points, :integer
    field :played_at, :utc_datetime

    belongs_to :leaderboard, Leaderboard
    has_many :scores, Score
    many_to_many :players, Player, join_through: Score

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(game, attrs) do
    game
    |> cast(attrs, [:player_count, :rounds, :leftover_points, :played_at])
    |> validate_required([:player_count, :rounds, :leftover_points, :played_at])
    |> cast_assoc(:scores)
  end
end
