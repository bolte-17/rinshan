defmodule Rinshan.Records.Leaderboard do
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "leaderboards" do
    field :name, :string
    field :sheets_id, :string

    field :type, Ecto.Enum, values: [:club, :friendly, :tournament]
    field :year, :integer
    field :end_date, :date

    field :ruleset, Ecto.Enum, values: Rinshan.Records.Ruleset.versions()
    has_many :games, Rinshan.Records.Game

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(leaderboard, attrs) do
    leaderboard
    |> cast(attrs, [:name, :sheets_id, :ruleset, :type, :year, :end_date])
    |> validate_required([:name, :ruleset])
  end

  @doc """
  The leaderboard's end date: its explicit `end_date` if set, otherwise
  December 31 of its `year` (used by friendly leaderboards).
  """
  @spec effective_end_date(%__MODULE__{}) :: Date.t() | nil
  def effective_end_date(%__MODULE__{end_date: %Date{} = date}), do: date

  def effective_end_date(%__MODULE__{year: year}) when is_integer(year),
    do: Date.new!(year, 12, 31)

  def effective_end_date(%__MODULE__{}), do: nil

  defmodule PlayerRanking do
    defstruct [:id, :player, :rank, :rating, :rating_delta, score: 0, hanchan: 0]
  end

  defmodule Query do
    alias Rinshan.Records.Player
    import Ecto.Query

    def players_ranked(players_query \\ Player, leaderboard_id, player_count) do
      query =
        from(player in players_query,
          join: score in assoc(player, :scores),
          join: game in assoc(score, :game),
          select: %PlayerRanking{
            id: player.id,
            player: player,
            score: sum(score.plus_minus_tenths) / 10.0,
            hanchan: sum(game.rounds) / 2.0,
            rank: rank() |> over(order_by: {:desc, sum(score.plus_minus_tenths)})
          },
          where: game.leaderboard_id == ^leaderboard_id,
          group_by: player.id,
          order_by: [desc: sum(score.plus_minus_tenths)]
        )

      if not is_nil(player_count) do
        query |> where([_, _, game], game.player_count == ^player_count)
      else
        query
      end
    end
  end
end
