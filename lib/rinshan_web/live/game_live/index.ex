defmodule RinshanWeb.GameLive.Index do
  use RinshanWeb, :live_view

  alias Rinshan.Records
  alias Rinshan.Records.Score

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Listing Games
        <:actions>
          <.button variant="primary" navigate={~p"/games/new"}>
            <.icon name="hero-plus" /> New Game
          </.button>
        </:actions>
      </.header>

      <div class="grid xl:grid-cols-2 gap-8 justify-center-safe">
        <div :for={{_, game} <- @streams.games} class="card card-md w-128">
          <div class="card-body">
            <h2 class="card-title">
              {"#{display_game_mode(game)} - #{DateTime.to_string(game.played_at)}"}
            </h2>
            <div class="grid grid-cols-2 grid-rows-2 grid-flow-col gap-2 max-w-s">
              <div
                :for={
                  {score, idx} <-
                    game.scores |> Enum.sort_by(& &1.points, :desc) |> Enum.with_index(1)
                }
                class="flex px-2 gap-2 rounded-lg bg-gray-200/50"
              >
                <span class="w-6">{ordinal(idx)}</span>
                <.link :if={score.player} navigate={~p"/players/#{score.player.id}"}>
                  {score.player.name}
                </.link>
                <%!-- <span>({display_skill({score.skill_mu, score.skill_sigma})})</span> --%>
                <span class="flex-grow text-right">{score.points}</span>
                <span class="w-8 text-right">{Score.score_with_uma(%{score | game: game})}</span>
              </div>
            </div>
          </div>
        </div>
      </div>

      <%!-- <.table
        id="games"
        rows={@streams.games}
        row_click={fn {_id, game} -> JS.navigate(~p"/games/#{game}") end}
      >
        <:col :let={{_id, game}} label="Player count">{game.player_count}</:col>
        <:col :let={{_id, game}} label="Rounds">{game.rounds}</:col>
        <:col :let={{_id, game}} label="Leftover points">{game.leftover_points}</:col>
        <:col :let={{_id, game}} label="Played at">{game.played_at}</:col>
        <:action :let={{_id, game}}>
          <div class="sr-only">
            <.link navigate={~p"/games/#{game}"}>Show</.link>
          </div>
          <.link navigate={~p"/games/#{game}/edit"}>Edit</.link>
        </:action>
        <:action :let={{id, game}}>
          <.link
            phx-click={JS.push("delete", value: %{id: game.id}) |> hide("##{id}")}
            data-confirm="Are you sure?"
          >
            Delete
          </.link>
        </:action>
      </.table> --%>
    </Layouts.app>
    """
  end

  defp display_game_mode(%{player_count: player_count, rounds: rounds}) do
    round_term =
      case rounds do
        1 -> "東 East-Only"
        2 -> "南 East-South"
      end

    player_count_str =
      case player_count do
        3 -> "三 3-Player"
        4 -> "四 4-Player"
      end

    "#{player_count_str} #{round_term}"
  end

  defp ordinal(i) do
    case i do
      1 -> "1st"
      2 -> "2nd"
      3 -> "3rd"
      4 -> "4th"
    end
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Listing Games")
     |> stream(:games, list_games())}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    game = Records.get_game!(id)
    {:ok, _} = Records.delete_game(game)

    {:noreply, stream_delete(socket, :games, game)}
  end

  defp list_games() do
    Records.list_games()
  end
end
