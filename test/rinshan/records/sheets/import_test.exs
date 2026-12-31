defmodule Rinshan.Records.Sheets.ImportTest do
  use Rinshan.DataCase, async: true
  use Oban.Testing, repo: Rinshan.Repo

  import ExUnit.CaptureLog

  alias Rinshan.Records
  alias Rinshan.Records.Game
  alias Rinshan.Records.Player
  alias Rinshan.Records.Sheets.Import
  alias Rinshan.Records.Sheets.PerGame
  alias Rinshan.Records.Sheets.PerPlayer
  alias Rinshan.RecordsFixtures

  defp registry_entry(discord_id, opts \\ []) do
    %{
      discord_id: discord_id,
      name: Keyword.get(opts, :name),
      paid_membership: Keyword.get(opts, :paid, false)
    }
  end

  describe "format dispatch" do
    test "formats are registered per sheet generation" do
      assert Import.formats() == %{
               2024 => PerGame,
               2025 => PerGame,
               2026 => PerPlayer,
               2027 => PerPlayer
             }

      assert Import.supported?(%Rinshan.Records.Leaderboard{year: 2025})
      refute Import.supported?(%Rinshan.Records.Leaderboard{year: 2023})
    end

    test "format_for/1 raises for unregistered years" do
      leaderboard = %Rinshan.Records.Leaderboard{name: "Club 2023", year: 2023}
      assert_raise ArgumentError, fn -> Import.format_for(leaderboard) end
    end
  end

  describe "merge_registry/1" do
    test "later year registries win" do
      merged =
        Import.merge_registry([
          {{2026, 1}, registry_entry("alice", name: "Alice 2026")},
          {{2027, 2}, registry_entry("alice", name: "Alice 2027")}
        ])

      assert [%{discord_id: "alice", name: "Alice 2027", year: 2027}] = merged
    end

    test "empty later names do not wipe earlier values" do
      merged =
        Import.merge_registry([
          {{2026, 1}, registry_entry("alice", name: "Alice 2026")},
          {{2027, 2}, registry_entry("alice")}
        ])

      assert [%{name: "Alice 2026"}] = merged
    end

    test "membership dates take the latest paid year and survive unpaid later years" do
      merged =
        Import.merge_registry([
          {{2026, 1}, registry_entry("alice", name: "Alice", paid: true)},
          {{2027, 2}, registry_entry("alice", name: "Alice", paid: false)}
        ])

      assert [%{paid_through: ~D[2026-12-31]}] = merged
    end

    test "same-year boards do not override each other; first merged keeps the name" do
      merged =
        Import.merge_registry([
          {{2025, 3}, registry_entry("alice", name: "Club Name")},
          {{2025, 4}, registry_entry("alice", name: "Pre-Season Name")}
        ])

      assert [%{name: "Club Name", year: 2025}] = merged
    end
  end

  describe "put_players/2" do
    test "creates new players, falling back to the handle for a name" do
      rows = Import.merge_registry([{{2026, 1}, registry_entry("alice")}])

      assert %{players_created: 1, players_updated: 0} = Import.put_players(rows)

      assert %Player{name: "alice", discord_id: "alice", paid_through: nil} =
               Repo.get_by!(Player, discord_id: "alice")
    end

    test "never renames players already in the database" do
      RecordsFixtures.player_fixture(%{discord_id: "alice", name: "Real Name"})
      rows = Import.merge_registry([{{2026, 1}, registry_entry("alice", name: "Sheet Name")}])

      assert %{players_created: 0, players_updated: 0} = Import.put_players(rows)
      assert Repo.get_by!(Player, discord_id: "alice").name == "Real Name"
    end

    test "fills in a missing paid_through without overwriting an existing one" do
      RecordsFixtures.player_fixture(%{
        discord_id: "alice",
        discord_uid: nil,
        paid_through: nil
      })

      RecordsFixtures.player_fixture(%{
        discord_id: "bob",
        discord_uid: nil,
        paid_through: ~D[2025-06-01]
      })

      rows =
        Import.merge_registry([
          {{2026, 1}, registry_entry("alice", name: "Alice", paid: true)},
          {{2026, 1}, registry_entry("bob", name: "Bob", paid: true)}
        ])

      assert %{players_created: 0, players_updated: 1} = Import.put_players(rows)
      assert Repo.get_by!(Player, discord_id: "alice").paid_through == ~D[2026-12-31]
      assert Repo.get_by!(Player, discord_id: "bob").paid_through == ~D[2025-06-01]
    end

    test "dry run writes nothing" do
      rows = Import.merge_registry([{{2026, 1}, registry_entry("alice")}])

      assert %{players_created: 1} = Import.put_players(rows, dry_run: true)
      assert Repo.all(Player) == []
    end
  end

  describe "sync_leaderboard/2 error contract" do
    test "unsupported years return an error tuple" do
      leaderboard =
        RecordsFixtures.leaderboard_fixture(%{name: "Old Cup", year: 2023, ruleset: :qcr_2025})

      assert {:error, {:unsupported_year, 2023}} = Import.sync_leaderboard(leaderboard)
    end

    test "unreadable sheets return an error tuple instead of raising" do
      # in the test env GSS has no credentials, so every API read degrades to
      # an error - the contract is a clean {:error, _} from tab probing
      leaderboard =
        RecordsFixtures.leaderboard_fixture(%{name: "Club 2026", year: 2026, sheets_id: "nope"})

      assert {:error, _reason} = Import.sync_leaderboard(leaderboard)
    end

    test "a crashing sheet process cannot escape as an exit" do
      # a non-binary sheets_id crashes the GSS GenServer during its metadata
      # query; the caller must still receive an {:error, _} tuple
      leaderboard = %Rinshan.Records.Leaderboard{
        name: "Weird",
        year: 2026,
        ruleset: :qcr_2026,
        type: :club,
        sheets_id: %{not: "a string"}
      }

      assert {:error, _} = Import.sync_leaderboard(leaderboard)
    end
  end

  describe "sync_all/1 resilience" do
    test "unreachable sheets downgrade to zero counts instead of aborting the batch" do
      RecordsFixtures.leaderboard_fixture(%{name: "Club 2026", year: 2026, sheets_id: "nope"})

      RecordsFixtures.leaderboard_fixture(%{
        name: "Friendly 2026",
        year: 2026,
        sheets_id: "nope2"
      })

      summary = Import.sync_all()

      assert summary.players == %{players_created: 0, players_updated: 0}

      assert Enum.all?(summary.leaderboards, fn {_name, counts} ->
               counts == %{
                 games_inserted: 0,
                 games_skipped: 0,
                 games_failed: 0,
                 refresh_bounds: %{}
               }
             end)
    end
  end

  describe "put_games/3" do
    defp game_attrs(second, discord_id) do
      {:ok, played_at, _} = DateTime.from_iso8601("2026-03-01 20:0#{second}:00Z")

      scores =
        for {handle, seat, rank} <- [
              {discord_id, "east", 1},
              {"p2", "south", 2},
              {"p3", "west", 3}
            ] do
          %{
            "seat" => seat,
            "points" => 35000,
            "rank" => rank,
            "uma" => 0,
            "penalty" => 0,
            "plus_minus_tenths" => 0,
            "player" => %{"discord_id" => handle}
          }
        end

      %{
        "played_at" => played_at,
        "rounds" => 1,
        "player_count" => 3,
        "leftover_points" => 0,
        "scores" => scores
      }
    end

    setup do
      {:ok, leaderboard: RecordsFixtures.leaderboard_fixture(%{name: "Club 2026"})}
    end

    test "inserts games and upserts unseen players", %{leaderboard: leaderboard} do
      assert %{games_inserted: 1, games_skipped: 0, games_failed: 0} =
               Import.put_games(leaderboard, [game_attrs(1, "alice")])

      assert [%Game{}] =
               Records.list_games() |> Enum.filter(&(&1.leaderboard_id == leaderboard.id))

      assert Repo.get_by!(Player, discord_id: "alice")
    end

    test "re-running skips already recorded played_at values", %{leaderboard: leaderboard} do
      attrs = [game_attrs(1, "alice"), game_attrs(2, "bob")]

      assert %{games_inserted: 2} = Import.put_games(leaderboard, attrs)
      assert %{games_inserted: 0, games_skipped: 2} = Import.put_games(leaderboard, attrs)
    end

    test "duplicated Games rows in one batch are deduped, not double-inserted",
         %{leaderboard: leaderboard} do
      one = game_attrs(1, "alice")

      assert %{games_inserted: 1, games_skipped: 1, games_failed: 0} =
               Import.put_games(leaderboard, [one, one])

      assert [%Game{}] = Enum.filter(Records.list_games(), &(&1.leaderboard_id == leaderboard.id))
    end

    test "games on other leaderboards with the same played_at are not deduped",
         %{leaderboard: leaderboard} do
      other = RecordsFixtures.leaderboard_fixture(%{name: "Friendly 2026"})
      attrs = game_attrs(1, "alice")

      assert %{games_inserted: 1} = Import.put_games(leaderboard, [attrs])
      assert %{games_inserted: 1, games_skipped: 0} = Import.put_games(other, [attrs])
    end

    test "invalid games are counted as failures, not raised", %{leaderboard: leaderboard} do
      broken = put_in(game_attrs(1, "alice"), ["scores", Access.at(0), "plus_minus_tenths"], nil)

      log =
        capture_log(fn ->
          assert %{games_inserted: 0, games_failed: 1} = Import.put_games(leaderboard, [broken])
        end)

      assert log =~ "plus_minus_tenths"
      assert Records.list_games() == []
    end

    defp yonma_attrs(second, discord_id) do
      attrs = game_attrs(second, discord_id)

      Map.merge(attrs, %{
        "player_count" => 4,
        "scores" =>
          attrs["scores"] ++
            [
              %{
                "seat" => "north",
                "points" => 18_000,
                "rank" => 4,
                "uma" => 0,
                "penalty" => 0,
                "plus_minus_tenths" => 0,
                "player" => %{"discord_id" => "p4"}
              }
            ]
      })
    end

    test "skips inline rating and tracks the earliest inserted game per player count",
         %{leaderboard: leaderboard} do
      early = game_attrs(3, "alice")
      late = yonma_attrs(7, "bob")

      assert %{games_inserted: 2, refresh_bounds: bounds} =
               Import.put_games(leaderboard, [late, early])

      assert bounds == %{
               3 => ~U[2026-03-01 20:03:00Z],
               4 => ~U[2026-03-01 20:07:00Z]
             }

      assert Enum.all?(Records.list_games(), fn game ->
               Enum.all?(game.scores, &is_nil(&1.skill_mu))
             end)

      # scheduling is the sync caller's job, not put_games'
      assert all_enqueued() == []
    end

    test "skipped games contribute no refresh bounds", %{leaderboard: leaderboard} do
      assert %{refresh_bounds: %{3 => _}} =
               Import.put_games(leaderboard, [game_attrs(1, "alice")])

      assert %{games_inserted: 0, refresh_bounds: bounds} =
               Import.put_games(leaderboard, [game_attrs(1, "alice")])

      assert bounds == %{}
    end
  end

  describe "rating refreshes after import" do
    alias Rinshan.Records.{Ratings, Score}
    alias Rinshan.Records.Ratings.RefreshWorker

    test "enqueue_refreshes turns run bounds into one job per touched player count" do
      bounds = %{3 => ~U[2026-03-01 20:03:00Z], 4 => ~U[2026-03-01 20:07:00Z]}

      assert Ratings.enqueue_refreshes(bounds) == [3, 4]
      assert Ratings.enqueue_refreshes(bounds, dry_run: true) == []

      assert 2 = length(all_enqueued(worker: RefreshWorker))
    end

    test "the queued refresh rates the skipped-import games end to end" do
      leaderboard = RecordsFixtures.leaderboard_fixture(%{name: "Club 2026"})
      Import.put_games(leaderboard, [game_attrs(3, "alice"), game_attrs(7, "alice")])

      assert %{games: 2, updated: 6, scope: :full} = Ratings.refresh(3)

      rated =
        from(s in Score,
          join: g in assoc(s, :game),
          where: g.leaderboard_id == ^leaderboard.id,
          select: s.skill_mu
        )
        |> Repo.all()

      assert Enum.count(rated, &is_float/1) == 6
    end
  end
end
