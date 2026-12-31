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
          <:col :let={row} label="Player">{row.player.name}</:col>
          <:col :let={row} label="Rating" align="end">
            {display_skill(row.rating)}
          </:col>
          <:col :let={row} label="Total" align="end">{row.score}</:col>
          <:col :let={row} label="Avg" align="end">
            {:erlang.float_to_binary(row.score / row.hanchan, decimals: 2)}
          </:col>
          <:col :let={row} label="半荘" align="end">{row.hanchan}</:col>
        </.table>
      </div>
    </div>
    """
  end

  def display_player_count(3), do: "三 3-Player"
  def display_player_count(4), do: "四 4-Player"
end
