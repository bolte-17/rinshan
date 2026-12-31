defmodule RinshanWeb.ErrorHelpers do
  @moduledoc """
  Formats Ecto changeset errors for JSON API responses.
  """

  @doc """
  Converts a changeset's errors (including nested associations) into a map of
  field names to lists of formatted error messages.
  """
  @spec changeset_errors(Ecto.Changeset.t()) :: map()
  def changeset_errors(%Ecto.Changeset{} = changeset) do
    Ecto.Changeset.traverse_errors(changeset, &format_error/1)
  end

  @doc """
  Formats a single `{msg, opts}` error tuple into a readable message.

  Inclusion errors with string values (such as `Ecto.Enum` fields) are rendered
  with their allowed values. Other messages only interpolate `%{key}`
  placeholders present in `msg`, so internal options like `type:` are ignored.
  """
  @spec format_error({String.t(), keyword()}) :: String.t()
  def format_error({"is invalid", opts}) do
    enum = opts[:enum]

    if opts[:validation] == :inclusion and is_list(enum) and Enum.all?(enum, &is_binary/1) do
      "must be one of: #{Enum.join(enum, ", ")}"
    else
      "is invalid"
    end
  end

  def format_error({msg, opts}) do
    Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
      case Keyword.fetch(opts, String.to_existing_atom(key)) do
        {:ok, value} when is_binary(value) or is_atom(value) or is_number(value) ->
          to_string(value)

        _ ->
          ""
      end
    end)
  end
end
