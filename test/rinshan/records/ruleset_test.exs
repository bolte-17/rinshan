defmodule Rinshan.Records.RulesetTest do
  use ExUnit.Case, async: true

  alias Rinshan.Records.Ruleset

  test "versions/0 returns all defined ruleset versions" do
    assert Ruleset.versions() == [:qcr_2026, :qcr_2025]
  end

  test "get/1 returns the versioned ruleset definition" do
    assert %Ruleset{name: "QCR 2026", uma_4p: [12, 4, -4, -12]} = Ruleset.get(:qcr_2026)
    assert %Ruleset{name: "QCR 2025", uma_4p: [8, 3, -3, -8]} = Ruleset.get(:qcr_2025)
  end
end
