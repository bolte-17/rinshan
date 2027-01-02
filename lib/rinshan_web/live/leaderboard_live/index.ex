defmodule RinshanWeb.LeaderboardLive.Index do
  use RinshanWeb, :live_view
  import RinshanWeb.LeaderboardLive.Components
  import RinshanWeb.GameLive.Components

  alias Rinshan.Records
  alias Rinshan.Records.Sheets.ImportWorker

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_player={@current_player}>
      <div class="container mx-auto prose prose-headings:font-normal prose-a:text-primary">
        <h1>Leaderboard</h1>

        <details
          id="club-eligibility"
          class="not-prose -mt-2 mb-4 text-sm text-base-content/60"
        >
          <summary class="w-fit cursor-pointer select-none underline decoration-dotted underline-offset-2 hover:text-base-content/80">
            Club game eligibility requirements
          </summary>
          <div class="mt-2 space-y-2 text-base-content/70">
            <p>
              For a game to count toward the club leaderboard, the following conditions must be met:
            </p>
            <ol class="ml-5 list-decimal space-y-1">
              <li>
                The game is played at a club-hosted in-person meetup (private games and online games
                should only count toward the friendly leaderboard).
              </li>
              <li>
                The game follows the <.link
                  navigate="/ruleset"
                  class="link link-hover"
                >leaderboard ruleset</.link>.
              </li>
              <li>
                All players agree <strong>before the game starts</strong>
                that the game will count toward the leaderboard.
              </li>
              <li>
                All players must understand the <em>furiten</em>
                rule (i.e., players are sufficiently skilled).
              </li>
            </ol>
          </div>
        </details>

        <div class="not-prose mb-2 flex flex-col gap-y-2 sm:flex-row sm:items-center sm:gap-x-4 sm:gap-y-0">
          <form
            id="leaderboard-select-form"
            phx-change="change_leaderboard"
            class="w-full [&_.fieldset]:m-0 [&_.fieldset]:block [&_.fieldset]:p-0 [&_label]:flex sm:w-auto sm:flex-none"
          >
            <.input
              name="leaderboard"
              aria-label="Leaderboard"
              class="select w-full bg-base-100 text-lg font-semibold sm:w-auto"
              type="select"
              options={@leaderboards |> Enum.map(&{&1.name, slug(&1)})}
              value={slug(@leaderboard)}
            />
          </form>

          <div
            :if={@leaderboard}
            id="leaderboard-ruleset"
            class="flex flex-row items-center gap-x-4 pl-5 text-xs leading-tight text-base-content/60 sm:flex-col sm:items-start sm:gap-x-0 sm:pl-0"
          >
            <span>
              Ruleset:
              <.link navigate={ruleset_path(@leaderboard)} class="link link-hover font-medium">
                {ruleset_name(@leaderboard)}
              </.link>
            </span>
            <span :if={end_date = end_date_label(@leaderboard)}>Ends: {end_date}</span>
          </div>

          <div
            class="join w-full sm:ml-auto sm:w-auto sm:shrink-0"
            role="group"
            aria-label="Table size"
          >
            <.link
              :for={pc <- [4, 3]}
              id={"board-table-#{pc}"}
              patch={board_path(@leaderboard, pc)}
              class={[
                "btn btn-sm join-item flex-1 sm:flex-none",
                if(@table_size == pc, do: "btn-primary", else: "btn-ghost")
              ]}
            >
              {table_toggle_label(pc)}
            </.link>
          </div>
        </div>

        <.leaderboard_rankings_table
          leaderboard={@leaderboard}
          player_count={@table_size}
          leaderboard_rankings={@streams[stream_key(@table_size)]}
          total_rows={Map.fetch!(@rankings_totals, @table_size)}
          expanded={@rankings_expanded}
        />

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
    # the import chain broadcasts when it lands; re-render open boards.
    # no mount-time freshness ping — a gone-due chain row already runs
    # within seconds of any boot or resume (see ImportWorker)
    if connected?(socket), do: Phoenix.PubSub.subscribe(Rinshan.PubSub, "sheets:imported")

    socket
    |> assign(
      page_title: "Leaderboards",
      leaderboards: Records.list_leaderboards(),
      leaderboard: nil,
      table_size: nil
    )
    |> ok()
  end

  @impl true
  def handle_info(ImportWorker, socket) do
    {:noreply, reload_board(socket)}
  end

  # re-query the board after a background import without resetting the
  # user's expand toggle or table choice
  defp reload_board(%{assigns: %{leaderboard: leaderboard, table_size: table_size}} = socket)
       when not is_nil(leaderboard) and not is_nil(table_size) do
    load_board(socket, leaderboard, table_size, keep_expanded: true)
  end

  defp reload_board(socket), do: socket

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

      table_size = parse_table_size(unsigned_params["table"])

      socket
      |> load_board(leaderboard, table_size)
      |> noreply
    end
  end

  defp load_board(socket, leaderboard, table_size, opts \\ []) do
    yonma = Records.get_leaderboard_rankings(leaderboard, 4)
    sanma = Records.get_leaderboard_rankings(leaderboard, 3)

    socket =
      socket
      |> assign(
        leaderboard: leaderboard,
        table_size: table_size,
        rankings_totals: %{4 => length(yonma), 3 => length(sanma)},
        meta_tags: build_meta_tags(leaderboard, yonma, sanma)
      )
      |> stream(:yonma, yonma, reset: true)
      |> stream(:sanma, sanma, reset: true)
      |> stream(
        :recent_games,
        Records.get_leaderboard_games(leaderboard, player_count: table_size),
        reset: true
      )

    unless opts[:keep_expanded], do: assign(socket, :rankings_expanded, false), else: socket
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

  defp ruleset_name(%{ruleset: version}) when not is_nil(version) do
    version |> Records.Ruleset.get() |> Map.fetch!(:name)
  end

  defp ruleset_name(_), do: "QCR"

  defp ruleset_path(%{ruleset: :qcr_2027}), do: "/ruleset"
  defp ruleset_path(%{ruleset: :qcr_2026}), do: "/ruleset-2026"
  defp ruleset_path(%{ruleset: :qcr_2025}), do: "/ruleset-2025"
  defp ruleset_path(%{ruleset: :wrc_2025}), do: "/ruleset-wrc-2025"
  defp ruleset_path(_), do: "/ruleset"

  defp end_date_label(leaderboard) do
    case Records.Leaderboard.effective_end_date(leaderboard) do
      %Date{} = date -> Calendar.strftime(date, "%b %-d %Y")
      nil -> nil
    end
  end
end
