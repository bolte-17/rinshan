defmodule Rinshan.Records.Sheets do
  @moduledoc """
  Read-only helpers over the GSS (Google Sheets) client.

  Sheets are accessed through pooled `GSS.Spreadsheet` processes managed by
  `GSS.Spreadsheet.Supervisor`, authenticated with the service account
  configured under `:elixir_google_spreadsheets`.
  """

  alias GSS.Spreadsheet

  @typedoc """
  A sheet row as a map of snake_cased header name to raw cell value.

  Trailing blank cells are omitted by the Sheets API, so always read
  values with `Map.get/3` and a default.
  """
  @type row :: %{optional(String.t()) => String.t() | nil}

  @doc """
  Fetches a whole tab as header-keyed maps, dropping the header row and
  any fully blank rows.

  Returns `{:ok, rows}` or `{:error, reason}`. A missing or empty tab
  yields `{:ok, []}`. Duplicate headers receive positional suffixes
  (see `column_keys/1`) instead of silently collapsing.
  """
  @spec fetch_sheet(String.t(), String.t()) :: {:ok, [row()]} | {:error, term()}
  def fetch_sheet(sheets_id, tab) do
    with {:ok, pid} <- Spreadsheet.Supervisor.spreadsheet(sheets_id),
         {:ok, response} <- Spreadsheet.fetch(pid, tab),
         {:ok, headers, rows} <- table_rows(response) do
      keys = column_keys(headers)
      {:ok, rows |> Enum.reject(&blank_row?/1) |> Enum.map(&Map.new(Enum.zip(keys, &1)))}
    else
      :empty -> {:ok, []}
      {:error, reason} -> {:error, reason}
    end
  end

  # GSS types a fetched grid as a flat `[String.t()]` (`spreadsheet_data`) even
  # though the Sheets API answers with one list per row, so pin the real shape
  # here rather than leaking the dep's loose contract into `column_keys/1`. This
  # has to stay a public function with `@doc false`: Dialyzer analyses a `defp`
  # using the caller's argument type, which would defeat the `term()` input.
  @doc false
  @spec table_rows(term()) ::
          {:ok, [String.t() | nil], [[String.t() | nil]]} | :empty | {:error, term()}
  def table_rows([headers | rows]) when is_list(headers) do
    if Enum.all?(rows, &is_list/1), do: {:ok, headers, rows}, else: {:error, :unexpected_shape}
  end

  def table_rows([]), do: :empty
  def table_rows(other), do: {:error, {:unexpected_shape, other}}

  @doc """
  Snake-cases header names into map keys, disambiguating repeats with
  numeric suffixes: `["Score", "Score"]` becomes `["score", "score_2"]`.
  Unnamed (blank or missing) headers are treated as sharing one base key,
  so they too receive suffixes (`""`, `"_2"`, ...) instead of colliding to
  a `nil` key. This matters for the legacy `Raw Scores` tab, whose four
  placement columns share a `Score` header; without suffixes all but the
  last would vanish when building row maps.
  """
  @spec column_keys([String.t() | nil]) :: [String.t()]
  def column_keys(headers) do
    {keys, _taken} =
      Enum.map_reduce(headers, MapSet.new(), fn header, taken ->
        base = if is_binary(header), do: Recase.to_snake(header), else: ""
        key = dedupe_key(base, taken)
        {key, MapSet.put(taken, key)}
      end)

    keys
  end

  defp dedupe_key(base, taken) do
    if MapSet.member?(taken, base), do: dedupe_key(base, taken, 2), else: base
  end

  defp dedupe_key(base, taken, n) do
    candidate = "#{base}_#{n}"
    if MapSet.member?(taken, candidate), do: dedupe_key(base, taken, n + 1), else: candidate
  end

  @doc "Returns the tab titles present in the spreadsheet."
  @spec tabs(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def tabs(sheets_id) do
    with {:ok, pid} <- Spreadsheet.Supervisor.spreadsheet(sheets_id) do
      {:ok, pid |> Spreadsheet.sheets() |> Map.keys()}
    end
  end

  @doc """
  Verifies the spreadsheet exposes all `required` tabs, returning the
  missing ones as an error.
  """
  @spec require_tabs(String.t(), [String.t()]) :: :ok | {:error, {:missing_tabs, [String.t()]}}
  def require_tabs(sheets_id, required) do
    with {:ok, tabs} <- tabs(sheets_id) do
      case required -- tabs do
        [] -> :ok
        missing -> {:error, {:missing_tabs, missing}}
      end
    end
  end

  defp blank_row?(row), do: Enum.all?(row, &blank_cell?/1)

  defp blank_cell?(cell), do: is_nil(cell) or to_string(cell) == ""
end
