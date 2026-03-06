defmodule RinshanWeb.LeaderboardLive.Index do
  use RinshanWeb, :live_view

  alias Rinshan.Records

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Listing Leaderboards
        <:actions>
          <.button variant="primary" navigate={~p"/leaderboards/new"}>
            <.icon name="hero-plus" /> New Leaderboard
          </.button>
        </:actions>
      </.header>

      <.table
        id="leaderboards"
        rows={@streams.leaderboards}
        row_click={fn {_id, leaderboard} -> JS.navigate(~p"/leaderboards/#{leaderboard}") end}
      >
        <:col :let={{_id, leaderboard}} label="Name">{leaderboard.name}</:col>
        <:col :let={{_id, leaderboard}} label="Sheets ID">{leaderboard.sheets_id}</:col>
        <:col :let={{_id, leaderboard}} label="Ruleset">{leaderboard.ruleset}</:col>
        <:action :let={{_id, leaderboard}}>
          <div class="sr-only">
            <.link navigate={~p"/leaderboards/#{leaderboard}"}>Show</.link>
          </div>
          <.link navigate={~p"/leaderboards/#{leaderboard}/edit"}>Edit</.link>
        </:action>
        <:action :let={{id, leaderboard}}>
          <.link
            phx-click={JS.push("delete", value: %{id: leaderboard.id}) |> hide("##{id}")}
            data-confirm="Are you sure?"
          >
            Delete
          </.link>
        </:action>
      </.table>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Listing Leaderboards")
     |> stream(:leaderboards, list_leaderboards())}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    leaderboard = Records.get_leaderboard!(id)
    {:ok, _} = Records.delete_leaderboard(leaderboard)

    {:noreply, stream_delete(socket, :leaderboards, leaderboard)}
  end

  defp list_leaderboards() do
    Records.list_leaderboards()
  end
end
