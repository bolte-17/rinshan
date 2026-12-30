defmodule RinshanWeb.LeaderboardLive.Show do
  use RinshanWeb, :live_view
  import RinshanWeb.LeaderboardLive.Components

  alias Rinshan.Records

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="container mx-auto">
        <.header>
          <.button navigate={~p"/leaderboards"}>
            <.icon name="hero-arrow-left" />
          </.button>
          {@leaderboard.name} Leaderboard
        </.header>

        <.list>
          <:item title="Ruleset">{Records.Ruleset.get(@leaderboard.ruleset)}</:item>
        </.list>

        <div class="grid md:grid-cols-2 gap-2 w-full not-prose">
          <.leaderboard_rankings_table
            leaderboard={@leaderboard}
            player_count={4}
            leaderboard_rankings={@yonma_rankings}
          />
          <.leaderboard_rankings_table
            leaderboard={@leaderboard}
            player_count={3}
            leaderboard_rankings={@sanma_rankings}
          />
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    socket
    |> assign(:page_title, "Show Leaderboard")
    |> assign(:leaderboard, Records.get_leaderboard!(id))
    |> assign(:yonma_rankings, Records.get_leaderboard_rankings(String.to_integer(id), 4))
    |> assign(:sanma_rankings, Records.get_leaderboard_rankings(String.to_integer(id), 3))
    |> ok()
  end
end
