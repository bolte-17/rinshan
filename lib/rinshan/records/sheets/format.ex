defmodule Rinshan.Records.Sheets.Format do
  @moduledoc """
  Behaviour for leaderboard spreadsheet import formats.

  Each era of QCR leaderboard sheets has its own tab layout and column
  conventions; a format module owns translating one layout into the
  normalized shapes below. `Rinshan.Records.Sheets.Import` dispatches to
  a format per leaderboard and never touches raw sheet rows itself.

  Formats are named for the grain of their score data:

  * `Rinshan.Records.Sheets.PerPlayer` (2026+) - detail rows, one per
    player-seat across the `Games` and `Scores` tabs.
  * `Rinshan.Records.Sheets.PerGame` (2024/2025, to be built) - one wide
    pivoted row per game in the `Raw Scores` tab.
  """

  alias Rinshan.Records.Leaderboard

  @typedoc """
  A player as identified by a leaderboard's `Registry` tab.

  * `:paid_membership` - whether that registry marks the player as paid for
    the leaderboard's year (the import turns this into a `paid_through` date).
  """
  @type registry_entry :: %{
          required(:discord_id) => String.t(),
          name: String.t() | nil,
          paid_membership: boolean()
        }

  @typedoc """
  attrs directly consumable by `Rinshan.Records.record_game/2`:
  `"played_at"` (`DateTime`), `"rounds"`, `"player_count"`,
  `"leftover_points"`, and a non-empty `"scores"` list of maps with
  `"player"` params included.
  """
  @type game_params :: map()

  @doc "Tab titles that must exist on the spreadsheet before importing."
  @callback required_tabs() :: [String.t()]

  @doc "Parses the format's registry rows for a leaderboard."
  @callback registry(Leaderboard.t()) :: {:ok, [registry_entry()]} | {:error, term()}

  @doc """
  Parses the format's game rows into `record_game/2` attrs. Formats should
  log warnings (not fail) when sheet-supplied scores disagree with values
  recomputed from the leaderboard's ruleset.
  """
  @callback games(Leaderboard.t()) :: {:ok, [game_params()]} | {:error, term()}
end
