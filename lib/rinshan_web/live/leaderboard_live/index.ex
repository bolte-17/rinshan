defmodule RinshanWeb.LeaderboardLive.Index do
  use RinshanWeb, :live_view
  import RinshanWeb.LeaderboardLive.Components

  alias Rinshan.Records

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="container mx-auto prose prose-headings:font-normal prose-a:text-primary">
        <h1>Leaderboard</h1>
        You can find the current and previous seasonal leaderboards here.
        <h2>
          Current Leaderboards
        </h2>
        <div class="grid md:grid-cols-2 gap-2 w-full not-prose">
          <.leaderboard_rankings_table
            :for={{stream_key, {leaderboard, player_count}} <- @leaderboards_to_show}
            leaderboard={leaderboard}
            player_count={player_count}
            leaderboard_rankings={@streams[stream_key]}
          >
            <:title>
              <.link navigate={~p"/leaderboards/#{leaderboard.id}"}>
                {Recase.to_name("#{leaderboard.type} #{display_player_count(player_count)}")}
              </.link>
            </:title>
          </.leaderboard_rankings_table>
        </div>

        <h3>Past Leaderboards</h3>
        <ul>
          <li :for={leaderboard <- @past_leaderboards}>
            {leaderboard}
          </li>
        </ul>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    leaderboards = Records.list_leaderboards() |> Enum.sort_by(&{&1.year, &1.type}, :desc)
    {current, past} = leaderboards |> Enum.split_with(&(&1.year == hd(leaderboards).year))
    current_club = current |> Enum.find(&(&1.type == :club))
    current_friendly = current |> Enum.find(&(&1.type == :friendly))

    {:ok,
     socket
     |> assign(
       page_title: "Listing Leaderboards",
       leaderboards_to_show: [
         club_yonma: {current_club, 4},
         club_sanma: {current_club, 3},
         friendly_yonma: {current_friendly, 4},
         friendly_sanma: {current_friendly, 3}
       ],
       past_leaderboards: past
     )
     |> stream(
       :club_yonma,
       Records.get_leaderboard_rankings(current_club, 4)
     )
     |> stream(
       :club_sanma,
       Records.get_leaderboard_rankings(current_club, 3)
     )
     |> stream(
       :friendly_yonma,
       Records.get_leaderboard_rankings(current_friendly, 4)
     )
     |> stream(
       :friendly_sanma,
       Records.get_leaderboard_rankings(current_friendly, 3)
     )}
  end
end
