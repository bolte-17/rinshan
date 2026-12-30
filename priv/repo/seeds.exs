# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#
# Inside the script, you can read and write to any of your
# repositories directly:
#
#     Rinshan.Repo.insert!(%Rinshan.SomeSchema{})
#
# We recommend using the bang functions (`insert!`, `update!`
# and so on) as they will fail if something goes wrong.

alias Rinshan.Repo
alias Rinshan.Records.{Leaderboard, Ruleset}

if not Repo.exists?(Ruleset) do
  [
    %Ruleset{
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
    },
    %Ruleset{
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
  ]
  |> Enum.each(&Rinshan.Repo.insert!(&1))
end

if not Repo.exists?(Leaderboard) do
  qcr_2026 = Repo.get_by!(Ruleset, name: "QCR 2026")
  qcr_2025 = Repo.get_by!(Ruleset, name: "QCR 2025")

  [
    %Leaderboard{
      name: "Club 2026",
      sheets_id: "1dMdvIMltCKyr3H5uVEt2QMM5SPX3kLNALdis1cJ6BTw",
      ruleset: qcr_2026,
      type: :club,
      year: 2026
    },
    %Leaderboard{
      name: "Friendly 2026",
      sheets_id: "1H6zCG9tpvvTg-dfHUmJIScT9MP6-YzkAra8onLYg7AI",
      ruleset: qcr_2026,
      type: :friendly,
      year: 2026
    },
    %Leaderboard{
      name: "Club 2025",
      sheets_id: "1eXyLBo6lHmn1QvMbkPHxHivdCZNWYYjAmn8MWElAkt0",
      ruleset: qcr_2025,
      type: :club,
      year: 2025
    },
    %Leaderboard{
      name: "Club 2025 Pre-Season",
      sheets_id: "1xCSF-82TBTO7AA0LHA40IfUadIvO4Fa7s1xSs5L6aJg",
      ruleset: qcr_2025,
      type: :club,
      year: 2025
    },
    %Leaderboard{
      name: "Club 2024",
      sheets_id: "1w-uHWXMEQBrsjcwURkU5W_lBeLb8tvD2ljcphV29nNI",
      ruleset: qcr_2025,
      type: :club,
      year: 2024
    },
    %Leaderboard{
      name: "Friendly 2024",
      sheets_id: "1Jj4wLG_fJ1VDXaOj_MVtyDCtlYCJmsBsOhh5X3gHsWM",
      ruleset: qcr_2025,
      type: :friendly,
      year: 2024
    }
  ]
  |> Enum.each(&Rinshan.Repo.insert!(&1))
end
