defmodule Rinshan.Records.Player do
  use Ecto.Schema
  import Ecto.Changeset

  @name_min_length 2
  @name_max_length 48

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

  @doc "Maximum length accepted for the self-service display name."
  def name_max_length, do: @name_max_length

  @doc """
  Changeset for the player-editable display name: trimmed, then bounded to
  #{@name_min_length}..#{@name_max_length} characters. A plain overwrite by
  design -- no history is kept, duplicates are allowed, and the Discord
  snowflake (not the name) is the logical identity.
  """
  def name_changeset(%__MODULE__{} = player, attrs) do
    player
    |> cast(attrs, [:name])
    |> update_change(:name, fn
      name when is_binary(name) -> String.trim(name)
      name -> name
    end)
    |> validate_required(:name)
    |> validate_length(:name, min: @name_min_length, max: @name_max_length)
  end
end
