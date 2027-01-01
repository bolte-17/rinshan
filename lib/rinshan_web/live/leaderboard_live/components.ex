defmodule RinshanWeb.LeaderboardLive.Components do
  use RinshanWeb, :html

  attr :leaderboard, Rinshan.Records.Leaderboard
  attr :player_count, :integer

  attr :leaderboard_rankings, :list,
    doc: "list of {id, Rinshan.Records.Leaderboard.PlayerRanking}"

  attr :total_rows, :integer, default: 0, doc: "full row count, for the collapse control"
  attr :expanded, :boolean, default: false, doc: "whether a long list is shown in full"
  attr :class, :string, default: nil, doc: "extra classes on the outer container"

  slot :title

  # Row count under which the table fits its collapsed height, so short
  # boards render no control at all.
  @collapsible_rows 12

  def leaderboard_rankings_table(assigns) do
    assigns =
      assign(assigns, :collapsible, assigns.total_rows > @collapsible_rows)

    ~H"""
    <div class={[@class, "not-prose"]}>
      <h3 :if={@title != []}>
        {render_slot(assigns[:title])}
      </h3>
      <div
        id={"leaderboard-#{@leaderboard.id}-#{@player_count}"}
        class={["relative", @collapsible && !@expanded && "max-h-80 overflow-hidden"]}
      >
        <.table
          id={"leaderboard-#{@leaderboard.id}-#{@player_count}-rows"}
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
          <:col
            :let={row}
            label={
              help_header(%{
                label: "Rating",
                blurb: rating_blurb(),
                id: "rating-help-#{@player_count}"
              })
            }
            align="end"
          >
            <span
              id={"leaderboard-#{@leaderboard.id}-#{@player_count}-rating-#{row.player.id}"}
              class={tooltip_class(rating_tooltip(row))}
              title={rating_tooltip(row)}
            >
              {display_skill(row.rating)}
            </span>
          </:col>
          <:col :let={row} label="Total" align="end">
            <span id={"leaderboard-#{@leaderboard.id}-#{@player_count}-total-#{row.player.id}"}>
              {row.score}
            </span>
          </:col>
          <:col :let={row} label="Hanchan" align="end">{row.hanchan}</:col>
          <:col :let={row} label="Avg" align="end">
            <span id={"leaderboard-#{@leaderboard.id}-#{@player_count}-avg-#{row.player.id}"}>
              {avg_value(row)}
            </span>
          </:col>
        </.table>
        <div
          :if={@collapsible && !@expanded}
          class="pointer-events-none absolute inset-x-0 bottom-0 flex justify-center bg-gradient-to-t from-base-100 via-base-100/90 to-transparent pt-10 pb-1"
        >
          <button
            type="button"
            phx-click="expand-rankings"
            class="btn btn-sm btn-ghost pointer-events-auto"
          >
            Show all {@total_rows}
          </button>
        </div>
      </div>
      <button
        :if={@collapsible && @expanded}
        type="button"
        phx-click="collapse-rankings"
        class="btn btn-sm btn-ghost mt-1"
      >
        Show less
      </button>
    </div>
    """
  end

  def display_player_count(3), do: "三 3-Player"
  def display_player_count(4), do: "四 4-Player"

  @rating_blurb """
  Everyone starts at 0. Placing higher than the field's ratings expect \
  raises your rating; placing lower drops it. 四 Yonma and 三 Sanma are rated \
  separately, and ratings carry across years. Early numbers move fast and \
  settle as more games are recorded.\
  """

  # Zero-arity accessor: `@attr` inside ~H reads component assigns, not
  # module attributes, so templates must go through functions.
  defp rating_blurb, do: @rating_blurb

  attr :label, :string
  attr :blurb, :string
  attr :id, :string

  defp help_header(assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1">
      {@label}
      <span id={@id} class="cursor-help inline-flex" title={@blurb}>
        <.icon
          name="hero-information-circle"
          class="size-3.5 text-base-content/40 transition-colors hover:text-primary"
        />
      </span>
    </span>
    """
  end

  defp avg_value(%{hanchan: h, score: score}) when is_number(h) and h > 0,
    do: format_signed(score / h, 1)

  defp avg_value(_row), do: "–"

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
