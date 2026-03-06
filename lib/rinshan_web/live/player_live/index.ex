defmodule RinshanWeb.PlayerLive.Index do
  use RinshanWeb, :live_view

  alias Rinshan.Records

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Listing Players
        <:actions>
          <.button variant="primary" navigate={~p"/players/new"}>
            <.icon name="hero-plus" /> New Player
          </.button>
        </:actions>
      </.header>

      <.table
        id="players"
        rows={@streams.players}
        row_click={fn {_id, player} -> JS.navigate(~p"/players/#{player}") end}
      >
        <:col :let={{_id, player}} label="Name">{player.name}</:col>
        <:col :let={{_id, player}} label="Discord">{player.discord_id}</:col>
        <:col :let={{_id, player}} label="Discord uid">{player.discord_uid}</:col>
        <:col :let={{_id, player}} label="Paid through">{player.paid_through}</:col>
        <:action :let={{_id, player}}>
          <div class="sr-only">
            <.link navigate={~p"/players/#{player}"}>Show</.link>
          </div>
          <.link navigate={~p"/players/#{player}/edit"}>Edit</.link>
        </:action>
        <:action :let={{id, player}}>
          <.link
            phx-click={JS.push("delete", value: %{id: player.id}) |> hide("##{id}")}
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
     |> assign(:page_title, "Listing Players")
     |> stream(:players, list_players())}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    player = Records.get_player!(id)
    {:ok, _} = Records.delete_player(player)

    {:noreply, stream_delete(socket, :players, player)}
  end

  defp list_players() do
    Records.list_players()
  end
end
