defmodule RinshanWeb.GameLive.Show do
  use RinshanWeb, :live_view

  alias Rinshan.Records

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Game {@game.id}
        <:subtitle>This is a game record from your database.</:subtitle>
        <:actions>
          <.button navigate={~p"/games"}>
            <.icon name="hero-arrow-left" />
          </.button>
          <.button variant="primary" navigate={~p"/games/#{@game}/edit?return_to=show"}>
            <.icon name="hero-pencil-square" /> Edit game
          </.button>
        </:actions>
      </.header>

      <.list>
        <:item title="Player count">{@game.player_count}</:item>
        <:item title="Rounds">{@game.rounds}</:item>
        <:item title="Leftover points">{@game.leftover_points}</:item>
        <:item title="Played at">{@game.played_at}</:item>
      </.list>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Show Game")
     |> assign(:game, Records.get_game!(id))}
  end
end
