defmodule Rinshan.Records.Seat do
  @moduledoc """
  The initial seating winds of a mahjong game.

  Seats are core game semantics, not a spreadsheet detail: they order
  headbump tiebreaks (east, then south, then west, then north), label each
  `Score`, and reduce to three winds for sanma. This module is the single
  source of truth for that order and its parsing.
  """

  @type t :: :east | :south | :west | :north

  @order [:east, :south, :west, :north]

  @doc "All seats in headbump precedence order."
  @spec all() :: [t()]
  def all, do: @order

  @doc "Seats dealt for a game of `player_count` players (sanma omits north)."
  @spec for_players(pos_integer()) :: [t()]
  def for_players(3), do: [:east, :south, :west]
  def for_players(4), do: @order

  @doc """
  Headbump precedence index of a seat (0 for east), or `nil` when unknown.
  """
  @spec rank(t()) :: non_neg_integer() | nil
  def rank(seat), do: Enum.find_index(@order, fn known -> known == seat end)

  @doc "Parses a sheet/API seat label (e.g. \"East\", \"north\") to a seat atom."
  @spec from_label(String.t() | nil) :: t() | nil
  def from_label(nil), do: nil

  def from_label(label) when is_binary(label) do
    snake = label |> String.trim() |> Recase.to_snake()
    Enum.find(@order, fn seat -> Atom.to_string(seat) == snake end)
  end

  def from_label(_label), do: nil

  @doc "The stable string label of a seat (as stored via `Ecto.Enum`)."
  @spec label(t()) :: String.t()
  def label(seat) when seat in @order, do: Atom.to_string(seat)
end
