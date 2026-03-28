defmodule RinshanWeb.GameLive.Index do
  use RinshanWeb, :live_view

  alias Rinshan.Records
  import RinshanWeb.GameLive.Components

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Recent Games
        <:actions>
          <.button variant="primary" navigate={~p"/games/new"}>
            <.icon name="hero-plus" /> New Game
          </.button>
        </:actions>
      </.header>

      <div class="grid xl:grid-cols-2 gap-8 justify-center-safe">
        <.game_card :for={{_, game} <- @streams.games} game={game} />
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

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Listing Games")
     |> stream(:games, Records.recent_games())}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    game = Records.get_game!(id)
    {:ok, _} = Records.delete_game(game)

    {:noreply, stream_delete(socket, :games, game)}
  end
end
