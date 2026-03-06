defmodule RinshanWeb.LeaderboardLive.Show do
  use RinshanWeb, :live_view

  alias Rinshan.Records

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Leaderboard {@leaderboard.id}
        <:subtitle>This is a leaderboard record from your database.</:subtitle>
        <:actions>
          <.button navigate={~p"/leaderboards"}>
            <.icon name="hero-arrow-left" />
          </.button>
          <.button variant="primary" navigate={~p"/leaderboards/#{@leaderboard}/edit?return_to=show"}>
            <.icon name="hero-pencil-square" /> Edit leaderboard
          </.button>
        </:actions>
      </.header>

      <.list>
        <:item title="Name">{@leaderboard.name}</:item>
        <:item title="Sheets ID">{@leaderboard.sheets_id}</:item>
        <:item title="Ruleset">{@leaderboard.ruleset}</:item>
      </.list>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Show Leaderboard")
     |> assign(:leaderboard, Records.get_leaderboard!(id))}
  end
end
