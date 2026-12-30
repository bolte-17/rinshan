defmodule Rinshan.Records.Ruleset do
  use Ecto.Schema
  import Ecto.Changeset

  schema "rulesets" do
    field :name, :string
    field :base_ruleset, Ecto.Enum, values: [:mjs, :wrc]

    field :starting_score_4p, :integer
    field :target_score_4p, :integer
    field :uma_4p, {:array, :integer}

    field :starting_score_3p, :integer
    field :target_score_3p, :integer
    field :uma_3p, {:array, :integer}

    field :tiebreaker, Ecto.Enum, values: [:headbump, :split_uma]
    field :leftovers, Ecto.Enum, values: [:lost, :winners_split, :winner_headbump, :back]
    field :variations, :map

    has_many :leaderboards, Rinshan.Records.Leaderboard

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(ruleset, attrs) do
    ruleset
    |> cast(attrs, [
      :name,
      :target_score_3p,
      :target_score_4p,
      :starting_score_3p,
      :starting_score_4p,
      :uma_3p,
      :uma_4p,
      :tiebreaker,
      :variations,
      :base_ruleset
    ])
    |> validate_required([
      :name,
      :target_score_3p,
      :target_score_4p,
      :starting_score_3p,
      :starting_score_4p,
      :uma_3p,
      :uma_4p,
      :tiebreaker,
      :base_ruleset
    ])
  end
end
