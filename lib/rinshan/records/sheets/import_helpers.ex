defmodule Rinshan.Records.Sheets.ImportHelpers do
  @moduledoc """
  Raw cell and row parsing shared by every `Rinshan.Records.Sheets.Format`
  implementation: safe coercion of sheet strings, game-type vocabulary
  (Yonma/Sanma × Tonpuu/Hanchan), and the sheets' local-time convention
  (meetup timestamps recorded in America/New_York, stored UTC).
  """

  @player_counts %{"yonma" => 4, "sanma" => 3}
  @rounds %{"tonpuu" => 1, "hanchan" => 2}
  @local_time_zone "America/New_York"

  @doc "Strips surrounding whitespace; passes through nil and non-strings."
  def trim(nil), do: nil
  def trim(value) when is_binary(value), do: String.trim(value)
  def trim(value), do: value

  @doc "Parses an integer cell; returns `nil` for blanks and junk."
  def to_integer(nil), do: nil
  def to_integer(value) when is_integer(value), do: value

  def to_integer(value) when is_binary(value) do
    case Integer.parse(trim(value)) do
      {int, _} -> int
      :error -> nil
    end
  end

  def to_integer(_value), do: nil

  @doc """
  Maps a game-type label exactly matching `"<Yonma|Sanma> <Tonpuu|Hanchan>"`
  to `{player_count, rounds}` — the join key shared by the `Games` and
  `Game mode` columns. Anything else (extra tokens, unknown vocabulary)
  is rejected: these sheets' rows are programmatically generated, so strict
  matching is expected and deviations signal a real problem.
  """
  @spec game_type(String.t() | nil) :: {:ok, {3 | 4, pos_integer()}} | {:error, term()}
  def game_type(nil), do: {:error, :missing_game_type}

  def game_type(value) when is_binary(value) do
    case String.split(value) do
      [format, round] ->
        case {@player_counts[String.downcase(format)], @rounds[String.downcase(round)]} do
          {player_count, rounds}
          when is_integer(player_count) and is_integer(rounds) ->
            {:ok, {player_count, rounds}}

          _ ->
            {:error, {:unknown_game_type, value}}
        end

      _ ->
        {:error, {:unknown_game_type, value}}
    end
  end

  def game_type(_value), do: {:error, :missing_game_type}

  @doc """
  Normalizes `Registry` tab rows from either sheet generation into
  `registry_entry()` maps; rows without a Discord handle are dropped and
  extra columns (Mahjong Soul data, shirts, etc.) are ignored by design.
  """
  @spec registry_from_rows([map()]) :: [Rinshan.Records.Sheets.Format.registry_entry()]
  def registry_from_rows(rows) do
    rows
    |> Enum.map(&Map.new(&1, fn {key, value} -> {key, trim(value)} end))
    |> Enum.filter(& &1["discord_id"])
    |> Enum.map(fn row ->
      %{
        discord_id: row["discord_id"],
        name: row["name"],
        paid_membership: row["paid_membership"] == "yes"
      }
    end)
  end

  @doc """
  Parses a sheet timestamp (wall time at the meetup venue) into a UTC
  `DateTime`. Accepts strings and naive/date-time structs; returns
  `{:error, {:bad_timestamp, value}}` for anything else.
  """
  @spec parse_timestamp(term()) :: {:ok, DateTime.t()} | {:error, term()}
  def parse_timestamp(nil), do: {:error, :missing_timestamp}

  def parse_timestamp(%DateTime{} = datetime),
    do: {:ok, DateTime.shift_zone!(datetime, "Etc/UTC")}

  def parse_timestamp(%NaiveDateTime{} = naive), do: {:ok, to_utc(naive)}

  def parse_timestamp(value) when is_binary(value) do
    case NaiveDateTime.from_iso8601(value) do
      {:ok, naive} -> {:ok, to_utc(naive)}
      {:error, _} -> {:error, {:bad_timestamp, value}}
    end
  end

  def parse_timestamp(value), do: {:error, {:bad_timestamp, inspect(value)}}

  defp to_utc(naive) do
    naive
    |> DateTime.from_naive!(@local_time_zone)
    |> DateTime.shift_zone!("Etc/UTC")
  end
end
