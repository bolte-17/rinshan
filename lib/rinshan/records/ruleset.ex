defmodule Rinshan.Records.Ruleset do
  @moduledoc """
  Versioned leaderboard rulesets.

  Rulesets are fixed seasonal presets, so they live in Elixir rather than in the
  database. Leaderboards store a ruleset version key and resolve its definition
  through `get/1`.
  """

  @type version :: :qcr_2025 | :qcr_2026 | :qcr_2027 | :wrc_2025
  @type key :: version() | :mjs
  @type t :: %__MODULE__{}

  defstruct [
    :version,
    :name,
    :base_ruleset,
    :starting_score_3p,
    :target_score_3p,
    :uma_3p,
    :starting_score_4p,
    :target_score_4p,
    :uma_4p,
    :tiebreaker,
    :leftovers,
    :variations
  ]

  @mjs %{
    version: :mjs,
    name: "Mahjong Soul Ranked",
    base_ruleset: nil,
    starting_score_3p: 35000,
    target_score_3p: 35000,
    uma_3p: [15, 0, -15],
    starting_score_4p: 25000,
    target_score_4p: 25000,
    uma_4p: [15, 5, -5, -15],
    leftovers: :first_place,
    tiebreaker: :headbump,
    variations: %{
      "abortive_draws" => "on",
      "rounded_up_mangan" => "off",
      "agariyame_and_tenpaiyame" => "on",
      "south_west_extension" => "on",
      "kansai_chiitoi" => "off"
    }
  }

  @wrc_2025 %{
    version: :wrc_2025,
    name: "WRC 2025",
    base_ruleset: nil,
    starting_score_3p: 35000,
    target_score_3p: 35000,
    uma_3p: [16, 0, -16],
    starting_score_4p: 30000,
    target_score_4p: 30000,
    uma_4p: [15, 5, -5, -15],
    leftovers: :lost,
    tiebreaker: :split_uma,
    variations: %{
      "abortive_draws" => "off",
      "rounded_up_mangan" => "on",
      "agariyame_and_tenpaiyame" => "off",
      "south_west_extension" => "off",
      "kansai_chiitoi" => "off"
    }
  }

  @qcr_2027 %{
    version: :qcr_2027,
    name: "QCR 2027",
    base_ruleset: :wrc_2025,
    starting_score_3p: 35000,
    target_score_3p: 35000,
    uma_3p: [30, 0, -30],
    starting_score_4p: 25000,
    target_score_4p: 25000,
    uma_4p: [30, 10, -10, -30],
    leftovers: :lost,
    tiebreaker: :split_uma,
    variations: %{
      "abortive_draws" => "off",
      "rounded_up_mangan" => "on",
      "agariyame_and_tenpaiyame" => "off",
      "south_west_extension" => "off",
      "kansai_chiitoi" => "on",
      "local_yaku" => ["uumensai", "mantanhon", "open_riichi"]
    }
  }

  @qcr_2026 %{
    version: :qcr_2026,
    name: "QCR 2026",
    base_ruleset: :mjs,
    starting_score_3p: 35000,
    target_score_3p: 35000,
    uma_3p: [12, 0, -12],
    starting_score_4p: 25000,
    target_score_4p: 25000,
    uma_4p: [12, 4, -4, -12],
    leftovers: :lost,
    tiebreaker: :split_uma,
    variations: %{
      "abortive_draws" => "off",
      "rounded_up_mangan" => "on",
      "agariyame_and_tenpaiyame" => "off",
      "south_west_extension" => "off",
      "kansai_chiitoi" => "on",
      "local_yaku" => ["shiiaruraotai", "open_riichi"]
    }
  }

  @qcr_2025 %{
    version: :qcr_2025,
    name: "QCR 2025",
    base_ruleset: :mjs,
    starting_score_3p: 35000,
    target_score_3p: 35000,
    uma_3p: [8, 0, -8],
    starting_score_4p: 25000,
    target_score_4p: 25000,
    uma_4p: [8, 3, -3, -8],
    leftovers: :lost,
    tiebreaker: :headbump,
    variations: %{
      "abortive_draws" => "off",
      "rounded_up_mangan" => "on",
      "agariyame_and_tenpaiyame" => "off",
      "south_west_extension" => "off"
    }
  }

  @versions [:qcr_2027, :qcr_2026, :qcr_2025, :wrc_2025]

  @rulesets %{
    qcr_2027: @qcr_2027,
    qcr_2026: @qcr_2026,
    qcr_2025: @qcr_2025,
    wrc_2025: @wrc_2025,
    mjs: @mjs
  }

  @doc """
  Returns the available ruleset versions.
  """
  def versions, do: @versions

  @doc """
  Returns the ruleset definition for the given version or baseline key.
  """
  @spec get(key()) :: %__MODULE__{}
  def get(version), do: struct!(__MODULE__, Map.fetch!(@rulesets, version))
end
