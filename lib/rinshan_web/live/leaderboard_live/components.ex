defmodule RinshanWeb.LeaderboardLive.Components do
  use RinshanWeb, :html

  attr :leaderboard, Rinshan.Records.Leaderboard
  attr :player_count, :integer

  attr :leaderboard_rankings, :list,
    doc: "list of {id, Rinshan.Records.Leaderboard.PlayerRanking}"

  slot :title

  def leaderboard_rankings_table(assigns) do
    ~H"""
    <div>
      <h3 :if={@title != []}>
        {render_slot(assigns[:title])}
      </h3>
      <h3 :if={@title == []}>
        {display_player_count(@player_count)}
      </h3>
      <div class="max-h-80 overflow-y-auto scrollbar-none">
        <.table
          id={"leaderboard-#{@leaderboard.id}-#{@player_count}"}
          rows={@leaderboard_rankings}
          class="table-zebra table-pin-rows table-xs table-auto"
        >
          <:col :let={row}>
            {row.rank}
          </:col>
          <:col :let={row} label="Player">
            <.link
              id={"leaderboard-#{@leaderboard.id}-#{@player_count}-player-#{row.player.id}"}
              navigate={~p"/players/#{row.player.id}?table=#{@player_count}"}
              class="link link-hover no-underline hover:underline hover:text-primary"
            >
              {row.player.name}
            </.link>
          </:col>
          <:col :let={row} label="Rating" align="end">
            <span
              id={"leaderboard-#{@leaderboard.id}-#{@player_count}-rating-#{row.player.id}"}
              class={tooltip_class(rating_tooltip(row))}
              title={rating_tooltip(row)}
            >
              {display_skill(row.rating)}
            </span>
          </:col>
          <:col :let={row} label="Total" align="end">
            <span
              id={"leaderboard-#{@leaderboard.id}-#{@player_count}-total-#{row.player.id}"}
              class={tooltip_class(total_tooltip(row))}
              title={total_tooltip(row)}
            >
              {row.score}
            </span>
          </:col>
          <:col :let={row} label="半荘" align="end">{row.hanchan}</:col>
        </.table>
      </div>
    </div>
    """
  end

  def display_player_count(3), do: "三 3-Player"
  def display_player_count(4), do: "四 4-Player"

  defp total_tooltip(row) do
    case row.hanchan do
      h when is_number(h) and h > 0 -> "#{format_signed(row.score / h, 1)} / hanchan"
      _ -> nil
    end
  end

  defp rating_tooltip(%{rating_delta: delta}) when is_integer(delta),
    do: display_skill_delta(delta)

  defp rating_tooltip(_row), do: nil

  defp tooltip_class(nil), do: nil
  defp tooltip_class(_text), do: "underline decoration-dotted underline-offset-4 cursor-help"

  defp format_signed(value, decimals) do
    rounded = Float.round(value, decimals)

    cond do
      rounded > 0 -> "+#{:erlang.float_to_binary(rounded, decimals: decimals)}"
      rounded < 0 -> :erlang.float_to_binary(rounded, decimals: decimals)
      true -> :erlang.float_to_binary(0.0, decimals: decimals)
    end
  end
end
