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

alias Rinshan.Records.Leaderboard
alias Rinshan.Repo

if not Repo.exists?(Leaderboard) do
  [
    %Leaderboard{
      name: "Club 2026",
      sheets_id: "1dMdvIMltCKyr3H5uVEt2QMM5SPX3kLNALdis1cJ6BTw",
      ruleset: :qcr_2026,
      type: :club,
      year: 2026
    },
    %Leaderboard{
      name: "Friendly 2026",
      sheets_id: "1H6zCG9tpvvTg-dfHUmJIScT9MP6-YzkAra8onLYg7AI",
      ruleset: :qcr_2026,
      type: :friendly,
      year: 2026
    },
    %Leaderboard{
      name: "Club 2025",
      sheets_id: "1eXyLBo6lHmn1QvMbkPHxHivdCZNWYYjAmn8MWElAkt0",
      ruleset: :qcr_2025,
      type: :club,
      year: 2025
    },
    %Leaderboard{
      name: "Club 2025 Pre-Season",
      sheets_id: "1xCSF-82TBTO7AA0LHA40IfUadIvO4Fa7s1xSs5L6aJg",
      ruleset: :qcr_2025,
      type: :club,
      year: 2025
    },
    %Leaderboard{
      name: "Club 2024",
      sheets_id: "1w-uHWXMEQBrsjcwURkU5W_lBeLb8tvD2ljcphV29nNI",
      ruleset: :qcr_2025,
      type: :club,
      year: 2024
    },
    %Leaderboard{
      name: "Friendly 2024",
      sheets_id: "1Jj4wLG_fJ1VDXaOj_MVtyDCtlYCJmsBsOhh5X3gHsWM",
      ruleset: :qcr_2025,
      type: :friendly,
      year: 2024
    }
  ]
  |> Enum.each(&Repo.insert!/1)
end
