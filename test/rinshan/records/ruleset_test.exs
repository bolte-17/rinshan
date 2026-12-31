defmodule Rinshan.Records.RulesetTest do
  use ExUnit.Case, async: true

  alias Rinshan.Records.Ruleset

  test "versions/0 returns all defined ruleset versions" do
    assert Ruleset.versions() == [:qcr_2027, :qcr_2026, :qcr_2025, :wrc_2025]
  end

  test "get/1 returns the versioned ruleset definition" do
    assert %Ruleset{
             name: "QCR 2027",
             base_ruleset: :wrc_2025,
             uma_4p: [30, 10, -10, -30],
             uma_3p: [30, 0, -30],
             variations: %{"local_yaku" => ["uumensai", "mantanhon", "open_riichi"]}
           } = Ruleset.get(:qcr_2027)

    assert %Ruleset{
             name: "QCR 2026",
             base_ruleset: :mjs,
             uma_4p: [12, 4, -4, -12]
           } = Ruleset.get(:qcr_2026)

    assert %Ruleset{
             name: "QCR 2025",
             base_ruleset: :mjs,
             uma_4p: [8, 3, -3, -8]
           } = Ruleset.get(:qcr_2025)

    assert %Ruleset{
             name: "WRC 2025",
             base_ruleset: nil,
             starting_score_4p: 30000,
             uma_4p: [15, 5, -5, -15],
             tiebreaker: :split_uma,
             leftovers: :lost,
             variations: %{
               "abortive_draws" => "off",
               "rounded_up_mangan" => "on",
               "kansai_chiitoi" => "off"
             }
           } = Ruleset.get(:wrc_2025)

    assert %Ruleset{
             name: "Mahjong Soul Ranked",
             base_ruleset: nil,
             starting_score_4p: 25000,
             uma_4p: [15, 5, -5, -15],
             tiebreaker: :headbump,
             leftovers: :first_place,
             variations: %{
               "abortive_draws" => "on",
               "rounded_up_mangan" => "off",
               "agariyame_and_tenpaiyame" => "on",
               "south_west_extension" => "on"
             }
           } = Ruleset.get(:mjs)
  end
end
