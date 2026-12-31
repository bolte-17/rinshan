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
  yields `{:ok, []}`.
  """
  @spec fetch_sheet(String.t(), String.t()) :: {:ok, [row()]} | {:error, term()}
  def fetch_sheet(sheets_id, tab) do
    with {:ok, pid} <- Spreadsheet.Supervisor.spreadsheet(sheets_id),
         {:ok, [headers | rows]} <- Spreadsheet.fetch(pid, tab) do
      keys = Enum.map(headers, &Recase.to_snake/1)
      {:ok, rows |> Enum.reject(&blank_row?/1) |> Enum.map(&Map.new(Enum.zip(keys, &1)))}
    else
      {:ok, _} -> {:ok, []}
      {:error, _} = error -> error
      other -> {:error, other}
    end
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
