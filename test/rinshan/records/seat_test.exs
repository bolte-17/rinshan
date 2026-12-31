defmodule Rinshan.Records.SeatTest do
  use ExUnit.Case, async: true

  alias Rinshan.Records.Seat

  test "seat order is fixed mahjong precedence" do
    assert Seat.all() == [:east, :south, :west, :north]
    assert Seat.rank(:east) == 0
    assert Seat.rank(:north) == 3
    assert Seat.rank(:dragon) == nil
  end

  test "sanma omits north" do
    assert Seat.for_players(3) == [:east, :south, :west]
    assert Seat.for_players(4) == Seat.all()
  end

  test "from_label/1 parses sheet variants without accepting unknown winds" do
    assert Seat.from_label("East") == :east
    assert Seat.from_label(" north ") == :north
    assert Seat.from_label("South-East") == nil
    assert Seat.from_label(nil) == nil
    assert Seat.from_label(42) == nil
  end

  test "label round-trips through from_label" do
    for seat <- Seat.all() do
      assert Seat.from_label(Seat.label(seat)) == seat
    end
  end
end
