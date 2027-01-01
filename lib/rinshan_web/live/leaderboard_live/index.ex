defmodule RinshanWeb.LeaderboardLive.Index do
  use RinshanWeb, :live_view
  import RinshanWeb.LeaderboardLive.Components
  import RinshanWeb.GameLive.Components

  alias Rinshan.Records

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_player={@current_player}>
      <div class="container mx-auto prose prose-headings:font-normal prose-a:text-primary">
        <h1>Leaderboard</h1>
        <div class="not-prose flex flex-wrap items-center justify-between gap-2">
          <form id="leaderboard-select-form" phx-change="change_leaderboard">
            <.input
              name="leaderboard"
              class="select select-ghost appearance-none select-xl w-auto"
              type="select"
              options={@leaderboards |> Enum.map(&{&1.name, slug(&1)})}
              value={slug(@leaderboard)}
            />
          </form>

          <div class="join" role="group" aria-label="Table size">
            <.link
              :for={pc <- [4, 3]}
              id={"board-table-#{pc}"}
              patch={board_path(@leaderboard, pc)}
              class={[
                "btn btn-sm join-item",
                if(@table_size == pc, do: "btn-primary", else: "btn-ghost")
              ]}
            >
              {table_toggle_label(pc)}
            </.link>
          </div>

          <.leaderboard_rankings_table
            class="basis-full"
            leaderboard={@leaderboard}
            player_count={@table_size}
            leaderboard_rankings={@streams[stream_key(@table_size)]}
            total_rows={Map.fetch!(@rankings_totals, @table_size)}
            expanded={@rankings_expanded}
          />
        </div>

        <h3>
          Latest Games
        </h3>
        <div id="recent-games" phx-update="stream" class="not-prose space-y-3">
          <div :for={{dom_id, game} <- @streams.recent_games} id={dom_id}>
            <.game_card game={game} />
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    leaderboards = Records.list_leaderboards()

    socket
    |> assign(
      page_title: "Leaderboards",
      leaderboards: leaderboards
    )
    |> ok()
  end

  @impl true
  def handle_params(unsigned_params, _uri, %{assigns: %{leaderboards: leaderboards}} = socket) do
    active =
      if is_nil(unsigned_params["leaderboard_slug"]), do: Records.latest_active_leaderboard()

    if active do
      {:noreply, redirect(socket, to: ~p"/leaderboards/#{slug(active)}")}
    else
      leaderboard =
        leaderboards
        |> Enum.find(hd(leaderboards), &(slug(&1) == unsigned_params["leaderboard_slug"]))

      yonma = Records.get_leaderboard_rankings(leaderboard, 4)
      sanma = Records.get_leaderboard_rankings(leaderboard, 3)
      table_size = parse_table_size(unsigned_params["table"])

      socket
      |> assign(
        leaderboard: leaderboard,
        table_size: table_size,
        rankings_totals: %{4 => length(yonma), 3 => length(sanma)},
        rankings_expanded: false,
        meta_tags: build_meta_tags(leaderboard, yonma, sanma)
      )
      |> stream(:yonma, yonma, reset: true)
      |> stream(:sanma, sanma, reset: true)
      |> stream(
        :recent_games,
        Records.get_leaderboard_games(leaderboard, player_count: table_size),
        reset: true
      )
      |> noreply
    end
  end

  @top_players 5

  defp build_meta_tags(nil, _yonma, _sanma), do: []

  defp build_meta_tags(leaderboard, yonma, sanma) do
    lines =
      [{"四", yonma}, {"三", sanma}]
      |> Enum.reject(fn {_sym, rows} -> rows == [] end)
      |> Enum.map(fn {sym, rows} ->
        top =
          rows
          |> Enum.take(@top_players)
          |> Enum.map_join(" · ", fn row -> "##{row.rank} #{row.player.name}" end)

        "#{sym} #{top}"
      end)

    tags = [
      %{property: "og:title", content: "#{leaderboard.name} Leaderboard"},
      %{property: "og:url", content: url(~p"/leaderboards/#{slug(leaderboard)}")}
    ]

    if lines == [] do
      tags
    else
      tags ++ [%{property: "og:description", content: Enum.join(lines, "\n")}]
    end
  end

  @impl true
  def handle_event("change_leaderboard", %{"leaderboard" => leaderboard_slug}, socket) do
    socket
    |> push_patch(to: ~p"/leaderboards/#{leaderboard_slug}", replace: true)
    |> noreply()
  end

  def handle_event("expand-rankings", _params, socket) do
    {:noreply, assign(socket, :rankings_expanded, true)}
  end

  def handle_event("collapse-rankings", _params, socket) do
    {:noreply, assign(socket, :rankings_expanded, false)}
  end

  defp parse_table_size("3"), do: 3
  defp parse_table_size(_), do: 4

  defp stream_key(3), do: :sanma
  defp stream_key(4), do: :yonma

  defp table_toggle_label(3), do: "三 Sanma"
  defp table_toggle_label(4), do: "四 Yonma"

  defp board_path(leaderboard, player_count) do
    ~p"/leaderboards/#{slug(leaderboard)}?#{%{"table" => to_string(player_count)}}"
  end

  def slug(leaderboard) do
    Recase.to_kebab(leaderboard.name)
  end
end
