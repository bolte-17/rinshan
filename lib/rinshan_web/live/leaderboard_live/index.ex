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
        You can find the current and previous seasonal leaderboards here.
        <form phx-change="change_leaderboard">
          <.input
            name="leaderboard"
            class="select select-ghost appearance-none select-xl w-auto"
            type="select"
            options={@leaderboards |> Enum.map(&{&1.name, slug(&1)})}
            value={slug(@leaderboard)}
          />
        </form>
        <div class="grid md:grid-cols-2 gap-2 w-full not-prose">
          <.leaderboard_rankings_table
            :for={{type, player_count} <- [yonma: 4, sanma: 3]}
            leaderboard={@leaderboard}
            player_count={player_count}
            leaderboard_rankings={@streams[type]}
          >
            <:title>
              {Recase.to_name("#{type} #{display_player_count(player_count)}")}
            </:title>
          </.leaderboard_rankings_table>
        </div>

        <h3>
          Latest Games
        </h3>
        <div class="not-prose">
          <.game_card :for={{_, game} <- @streams.recent_games} game={game} />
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

      socket
      |> assign(
        leaderboard: leaderboard,
        meta_tags: build_meta_tags(leaderboard, yonma, sanma)
      )
      |> stream(:yonma, yonma)
      |> stream(:sanma, sanma)
      |> stream(
        :recent_games,
        Records.get_leaderboard_games(leaderboard)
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

  def slug(leaderboard) do
    Recase.to_kebab(leaderboard.name)
  end
end
