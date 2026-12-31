defmodule RinshanWeb.PlayerLive.Components do
  use RinshanWeb, :html

  alias Rinshan.Records.Ratings

  attr :id, :string, required: true
  attr :player_count, :integer, required: true
  attr :rating, :any, default: nil
  attr :stats, :map, required: true
  attr :history, :list, required: true

  def stat_card(assigns) do
    ~H"""
    <section id={@id} class="card bg-base-100 border border-base-300 shadow-sm">
      <div class="card-body gap-5">
        <div class="flex items-center justify-between gap-4">
          <h2 class="text-lg font-semibold">{table_title(@player_count)}</h2>
          <div class="text-right">
            <div id={"#{@id}-rating"} class="text-3xl font-bold tabular-nums text-primary">
              {display_skill(@rating)}
            </div>
            <div class="text-[11px] uppercase tracking-wider text-base-content/50">Rating</div>
          </div>
        </div>

        <dl class="grid grid-cols-3 gap-x-4 border-t border-base-200 pt-4">
          <.metric id={"#{@id}-games"} label="Games" value={to_string(@stats.games)} />
          <.metric id={"#{@id}-hanchan"} label="Hanchan (半荘)" value={format_half(@stats.hanchan)} />
          <.metric
            id={"#{@id}-avg-score"}
            label="Avg / hanchan"
            value={format_signed_decimal(@stats.avg_score)}
          />
        </dl>

        <div id={"#{@id}-placements"} class="border-b border-base-200 pb-4">
          <dl class={[
            "grid gap-2 text-center",
            if(@player_count == 4, do: "grid-cols-4", else: "grid-cols-3")
          ]}>
            <div :for={rank <- placement_ranks(@player_count)}>
              <dt class="text-xs text-base-content/60">{rank_label(rank)}</dt>
              <dd class="mt-0.5 text-lg font-semibold tabular-nums">
                <span id={"#{@id}-place-#{rank}"}>{@stats.placements[rank]}</span>
                <span
                  id={"#{@id}-place-#{rank}-pct"}
                  class="ml-1 text-xs font-normal text-base-content/50"
                >
                  {placement_share(@stats, rank)}
                </span>
              </dd>
            </div>
          </dl>
        </div>

        <div>
          <div class="text-xs font-medium uppercase tracking-wider text-base-content/60 mb-2">
            Rating history
          </div>
          <.rating_sparkline id={"#{@id}-sparkline"} history={@history} />
        </div>
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :value, :string, required: true
  attr :value_class, :any, default: nil

  defp metric(assigns) do
    ~H"""
    <div>
      <dt class="text-xs text-base-content/60">{@label}</dt>
      <dd id={@id} class={["mt-0.5 text-lg font-semibold tabular-nums", @value_class]}>{@value}</dd>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :history, :list, required: true

  def rating_sparkline(assigns) do
    assigns = assign(assigns, :chart, sparkline_geometry(assigns.history))

    ~H"""
    <div id={@id}>
      <%= if @chart do %>
        <div class="relative">
          <svg
            viewBox="0 0 1000 80"
            preserveAspectRatio="none"
            class="block w-full h-24 overflow-visible"
            role="img"
            aria-label="Rating history sparkline"
          >
            <line
              :for={tick <- @chart.ticks}
              x1={num(tick.x)}
              x2={num(tick.x)}
              y1="0"
              y2="76"
              class="stroke-base-content/10"
              stroke-width="1"
              vector-effect="non-scaling-stroke"
            />
            <line
              x1="0"
              x2="1000"
              y1={num(@chart.zero_y)}
              y2={num(@chart.zero_y)}
              class="stroke-base-content/25"
              stroke-width="1"
              stroke-dasharray="3 3"
              vector-effect="non-scaling-stroke"
            />
            <line
              x1="0"
              x2="1000"
              y1="76"
              y2="76"
              class="stroke-base-content/15"
              stroke-width="1"
              vector-effect="non-scaling-stroke"
            />
            <line
              :for={tick <- @chart.ticks}
              id={"#{@id}-year-tick-#{tick.year}"}
              x1={num(tick.x)}
              x2={num(tick.x)}
              y1="72"
              y2="80"
              class="stroke-base-content/40"
              stroke-width="1.5"
              vector-effect="non-scaling-stroke"
            />
            <polyline
              id={"#{@id}-line"}
              points={@chart.points_attr}
              fill="none"
              class="stroke-primary"
              stroke-width="2.5"
              stroke-linecap="round"
              stroke-linejoin="round"
              vector-effect="non-scaling-stroke"
            />
          </svg>
          <span
            class="pointer-events-none absolute size-2.5 -translate-x-1/2 -translate-y-1/2 rounded-full bg-primary"
            style={"left: #{num(@chart.last_x_pct)}%; top: #{num(@chart.last_y_pct)}%"}
            title={"Latest: #{@chart.last_points}"}
          />
          <div class="relative mt-1 h-4 text-xs text-base-content/60">
            <span
              :for={tick <- @chart.ticks}
              id={"#{@id}-year-label-#{tick.year}"}
              class={["absolute whitespace-nowrap tabular-nums", tick_label_class(tick.frac)]}
              style={"left: #{num(tick.frac * 100)}%"}
            >
              {tick.year}
            </span>
          </div>
        </div>
      <% else %>
        <div
          id={"#{@id}-empty"}
          class="flex h-24 items-center justify-center rounded-lg border border-dashed border-base-300 text-xs text-base-content/50"
        >
          No rated games yet
        </div>
      <% end %>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :points, :list, required: true
  attr :player_count, :integer, required: true

  def placement_chart(assigns) do
    assigns = assign(assigns, :geometry, placement_geometry(assigns.points, assigns.player_count))

    ~H"""
    <div>
      <%= if @points == [] do %>
        <div
          id={"#{@id}-empty"}
          class="flex h-48 items-center justify-center rounded-xl border border-dashed border-base-300 text-sm text-base-content/50"
        >
          No {@player_count}-player games recorded yet
        </div>
      <% else %>
        <svg
          id={@id}
          viewBox="0 0 560 232"
          class="w-full h-auto overflow-visible"
          role="img"
          aria-label="Recent game placements chart"
        >
          <g :for={r <- 1..@player_count}>
            <line
              x1="36"
              x2="544"
              y1={num(y_at(r, @player_count))}
              y2={num(y_at(r, @player_count))}
              class={if(r == 1, do: "stroke-primary/25", else: "stroke-base-content/15")}
              stroke-width="1"
            />
            <text
              x="8"
              y={num(y_at(r, @player_count) + 4)}
              font-size="12"
              class="fill-base-content/60"
            >
              {rank_label(r)}
            </text>
          </g>

          <polyline
            :if={length(@points) > 1}
            id={"#{@id}-line"}
            points={coords_to_string(@geometry.rank_coords)}
            fill="none"
            class="stroke-primary"
            stroke-width="2"
            stroke-linecap="round"
            stroke-linejoin="round"
          />

          <circle
            :for={dot <- @geometry.dots}
            id={"#{@id}-point-#{dot.game_id}"}
            cx={num(dot.x)}
            cy={num(dot.y)}
            r="3.5"
            class="fill-primary"
          >
            <title>{dot.title}</title>
          </circle>

          <g :for={star <- @geometry.stars} id={"#{@id}-star-#{star.game_id}"}>
            <title>{star.title}</title>
            <path
              d={star_path()}
              transform={"translate(#{num(star.x)}, #{num(star.y)}) scale(0.85) translate(-12, -12)"}
              class="fill-primary"
            />
          </g>

          <text x="36" y="224" font-size="11" class="fill-base-content/50">
            {short_date(List.first(@points).played_at)}
          </text>
          <text
            x="544"
            y="224"
            text-anchor="end"
            font-size="11"
            class="fill-base-content/50"
          >
            {short_date(List.last(@points).played_at)}
          </text>
        </svg>
      <% end %>
    </div>
    """
  end

  defp sparkline_geometry([]), do: nil

  defp sparkline_geometry(history) do
    first_year = hd(history).played_at.year

    entries = [
      {first_year, Ratings.ordinal_points(hd(history).before)}
      | Enum.map(history, fn h -> {h.played_at.year, Ratings.ordinal_points(h.after)} end)
    ]

    values = Enum.map(entries, &elem(&1, 1))
    count = length(entries)
    min_v = min(Enum.min(values), 0)
    max_v = max(Enum.max(values), 0)
    span = max(max_v - min_v, 1)

    pad_top = 6
    inner_h = 66

    frac_at = fn i -> i / max(count - 1, 1) end

    coords =
      values
      |> Enum.with_index()
      |> Enum.map(fn {v, i} ->
        x = frac_at.(i) * 1000
        y = pad_top + (max_v - v) * inner_h / span
        {x, y}
      end)

    {years, _} =
      entries
      |> Enum.with_index()
      |> Enum.reduce({[], nil}, fn {{year, _v}, i}, {acc, prev_year} ->
        if year != prev_year do
          {[{year, i} | acc], year}
        else
          {acc, prev_year}
        end
      end)

    ticks =
      years
      |> Enum.reverse()
      |> Enum.map(fn {year, i} -> %{year: year, frac: frac_at.(i), x: frac_at.(i) * 1000} end)

    {last_x, last_y} = List.last(coords)

    %{
      zero_y: pad_top + (max_v - 0) * inner_h / span,
      points_attr: coords_to_string(coords),
      ticks: ticks,
      last_x_pct: last_x / 1000 * 100,
      last_y_pct: last_y / 80 * 100,
      last_points: List.last(values)
    }
  end

  defp tick_label_class(frac) when frac <= 0.02, do: nil
  defp tick_label_class(frac) when frac >= 0.96, do: "-translate-x-full"
  defp tick_label_class(_frac), do: "-translate-x-1/2"

  defp placement_geometry([], _player_count), do: nil

  defp placement_geometry(points, player_count) do
    count = length(points)

    rank_coords =
      points
      |> Enum.with_index()
      |> Enum.map(fn {p, i} ->
        {x_at(i, count), y_at(p.rank, player_count)}
      end)

    dots =
      Enum.zip(rank_coords, points)
      |> Enum.reject(fn {_coord, p} -> p.starred end)
      |> Enum.map(fn {{x, y}, p} ->
        %{game_id: p.game_id, x: x, y: y, title: point_title(p)}
      end)

    stars =
      Enum.zip(rank_coords, points)
      |> Enum.filter(fn {_coord, p} -> p.starred end)
      |> Enum.map(fn {{x, y}, p} ->
        %{game_id: p.game_id, x: x, y: y, title: star_title(p)}
      end)

    %{
      rank_coords: rank_coords,
      dots: dots,
      stars: stars
    }
  end

  defp x_at(_i, count) when count <= 1, do: 36 + 508 / 2
  defp x_at(i, count), do: 36 + i * 508 / (count - 1)

  defp y_at(rank, player_count) do
    30 + (rank - 1) * 174 / max(player_count - 1, 1)
  end

  defp coords_to_string(coords) do
    Enum.map_join(coords, " ", fn {x, y} -> "#{num(x)},#{num(y)}" end)
  end

  defp num(value), do: value |> Float.round(1) |> to_string()

  defp table_title(3), do: "三 Sanma · 3-Player"
  defp table_title(4), do: "四 Yonma · 4-Player"

  defp rank_label(1), do: "1st"
  defp rank_label(2), do: "2nd"
  defp rank_label(3), do: "3rd"
  defp rank_label(4), do: "4th"
  defp rank_label(n), do: "#{n}th"

  defp format_half(value) do
    if value == trunc(value) do
      Integer.to_string(trunc(value))
    else
      :erlang.float_to_binary(value, decimals: 1)
    end
  end

  defp format_signed_decimal(nil), do: "–"

  defp format_signed_decimal(value) when is_float(value) do
    rounded = Float.round(value, 2)

    cond do
      rounded > 0 -> "+#{:erlang.float_to_binary(rounded, decimals: 2)}"
      rounded < 0 -> :erlang.float_to_binary(rounded, decimals: 2)
      true -> "0.00"
    end
  end

  defp placement_ranks(3), do: [1, 2, 3]
  defp placement_ranks(_player_count), do: [1, 2, 3, 4]

  defp placement_share(%{games: 0}, _rank), do: "–"

  defp placement_share(stats, rank) do
    pct = stats.placements[rank] / stats.games * 100
    "#{round(pct)}%"
  end

  defp point_title(point) do
    "#{rank_label(point.rank)} place · #{point.points} pts"
  end

  defp star_title(point) do
    "High score! #{point.points} pts (1st place)"
  end

  defp short_date(datetime), do: Calendar.strftime(datetime, "%b %-d")

  defp star_path,
    do: "M12 2l2.95 6.36L22 9.27l-5 4.87L18.18 21 12 17.77 5.82 21 7 14.14 2 9.27l7.05-.91L12 2z"
end
