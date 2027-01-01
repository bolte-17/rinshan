defmodule Rinshan.Records.Game do
  use Ecto.Schema
  import Ecto.Changeset
  alias Rinshan.Records.{Score, Player, Leaderboard}

  @type t :: %__MODULE__{}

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
    |> validate_inclusion(:rounds, [1, 2], message: "must be 1 (East-only) or 2 (East-South)")
    |> validate_inclusion(:player_count, [3, 4], message: "must be 3 (sanma) or 4 (yonma)")
    |> cast_assoc(:scores)
    |> validate_scores_count()
    |> validate_unique_players()
  end

  defp validate_scores_count(changeset) do
    player_count = get_field(changeset, :player_count)

    if is_integer(player_count) and not Keyword.has_key?(changeset.errors, :player_count) do
      case expected_scores_count(changeset) do
        nil -> changeset
        ^player_count -> changeset
        _ -> add_error(changeset, :player_count, "must match the number of scores")
      end
    else
      changeset
    end
  end

  defp expected_scores_count(changeset) do
    case get_change(changeset, :scores) do
      scores when is_list(scores) ->
        Enum.count(scores, &(&1.action not in [:delete, :replace]))

      _ ->
        if changeset.data.id && get_change(changeset, :player_count) do
          existing_scores_count(changeset.data)
        end
    end
  end

  defp existing_scores_count(game) do
    if Ecto.assoc_loaded?(game.scores) do
      length(game.scores)
    else
      game
      |> Ecto.assoc(:scores)
      |> Rinshan.Repo.aggregate(:count, :id)
    end
  end

  defp validate_unique_players(changeset) do
    case get_change(changeset, :scores) do
      scores when is_list(scores) ->
        player_ids =
          for score <- scores,
              score.action not in [:delete, :replace],
              player_id = get_field(score, :player_id),
              not is_nil(player_id),
              do: player_id

        duplicate_ids =
          player_ids
          |> Enum.frequencies()
          |> Enum.filter(fn {_id, count} -> count > 1 end)
          |> Enum.map(fn {id, _count} -> id end)
          |> MapSet.new()

        if MapSet.size(duplicate_ids) == 0 do
          changeset
        else
          updated_scores =
            Enum.map(scores, fn score ->
              player_id = get_field(score, :player_id)

              if score.action not in [:delete, :replace] and
                   MapSet.member?(duplicate_ids, player_id) do
                add_error(score, :player_id, "is duplicated in this game")
              else
                score
              end
            end)

          put_assoc(changeset, :scores, updated_scores)
        end

      _ ->
        changeset
    end
  end
end
