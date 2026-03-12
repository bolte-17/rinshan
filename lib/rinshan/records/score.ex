defmodule Rinshan.Records.Score do
  use Ecto.Schema
  import Ecto.Changeset

  schema "scores" do
    field :rank, :integer, virtual: true
    field :points, :integer
    field :chombo, :integer
    field :skill_mu, :float
    field :skill_sigma, :float

    belongs_to :player, Rinshan.Records.Player
    belongs_to :game, Rinshan.Records.Game
  end

  @doc false
  def changeset(score, attrs) do
    score
    |> cast(attrs, [:player_id, :game_id, :points, :chombo, :skill_mu, :skill_sigma])
    |> validate_required([:player_id, :game_id, :points, :chombo, :skill_mu, :skill_sigma])
  end

  def with_rank(query \\ __MODULE__) do
    import Ecto.Query

    from query,
      select_merge: %{rank: rank() |> over(partition_by: :game_id, order_by: [desc: :points])}
  end

  @umas %{
    qcr_2025: %{
      4 => [8, 3, -3, -8],
      3 => [8, 0, -8]
    },
    qcr_2026: %{
      4 => [12, 4, -4, -12],
      3 => [12, 0, -12]
    }
  }
  @paybacks %{
    4 => 25000,
    3 => 35000
  }
  @chombo_penalty -10
  def score_with_uma(%{
        points: points,
        rank: rank,
        chombo: chombo,
        game: %{player_count: player_count, rounds: rounds, leaderboard: %{ruleset: ruleset}}
      }) do
    Float.round(
      (points - @paybacks[player_count]) / 1000 + chombo * @chombo_penalty +
        Enum.at(@umas[ruleset][player_count], rank - 1) * rounds,
      1
    )
  end
end
