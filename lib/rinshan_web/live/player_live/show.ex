defmodule RinshanWeb.PlayerLive.Show do
  use RinshanWeb, :live_view

  import RinshanWeb.PlayerLive.Components
  import RinshanWeb.GameLive.Components

  alias Rinshan.Records
  alias Rinshan.Records.{Player, Ratings, Ruleset}

  @recent_games_limit 20

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_player={@current_player}>
      <div class="max-w-3xl mx-auto py-4 space-y-8">
        <div>
          <.link
            navigate={~p"/leaderboards"}
            class="inline-flex items-center gap-1.5 text-sm text-base-content/60 hover:text-primary transition-colors"
          >
            <.icon name="hero-arrow-left" class="size-4" />
            <span>Back to leaderboards</span>
          </.link>

          <div class="mt-4 flex flex-wrap items-start justify-between gap-4">
            <%= if @name_form do %>
              <.form
                for={@name_form}
                id="rename-player-form"
                phx-change="validate-name"
                phx-submit="save-name"
              >
                <div class="flex flex-wrap items-center gap-2">
                  <.input
                    field={@name_form[:name]}
                    type="text"
                    id="player-name-input"
                    phx-hook=".FocusNameInput"
                    phx-keydown="cancel-name"
                    phx-key="escape"
                    autocomplete="off"
                    maxlength={Player.name_max_length()}
                    class="input input-ghost w-56 sm:w-72 text-2xl sm:text-3xl font-bold tracking-tight px-2"
                  />
                  <button type="submit" id="save-name-btn" class="btn btn-primary btn-sm">
                    Save
                  </button>
                  <button
                    type="button"
                    id="cancel-name-btn"
                    phx-click="cancel-name"
                    class="btn btn-ghost btn-sm"
                  >
                    Cancel
                  </button>
                </div>
              </.form>
            <% else %>
              <div class="flex min-w-0 items-center gap-2.5">
                <h1 id="player-name" class="text-3xl sm:text-4xl font-bold tracking-tight">
                  {@player.name}
                </h1>
                <button
                  :if={@can_manage}
                  type="button"
                  id="edit-name-btn"
                  phx-click="edit-name"
                  aria-label="Edit display name"
                  class="shrink-0 text-base-content/40 transition-colors hover:text-primary"
                >
                  <.icon name="hero-pencil-square" class="size-5" />
                </button>
              </div>
            <% end %>
            <div class="join" role="group" aria-label="Table size">
              <.link
                :for={pc <- [4, 3]}
                id={"table-size-#{pc}"}
                patch={profile_path(@player.id, table: pc, trend_window: @trend_window)}
                class={[
                  "btn btn-sm join-item",
                  if(@table_size == pc, do: "btn-primary", else: "btn-ghost")
                ]}
              >
                {if(pc == 4, do: "四 Yonma", else: "三 Sanma")}
              </.link>
            </div>
          </div>
        </div>

        <.stat_card
          id={"player-stats-#{@table_size}"}
          player_count={@table_size}
          rating={@rating}
          stats={@stats}
          history={@history}
        />

        <section id="player-trend" class="card bg-base-100 border border-base-300 shadow-sm">
          <div class="card-body">
            <div class="flex flex-wrap items-center justify-between gap-4">
              <h2 class="text-lg font-semibold">Placement trend</h2>
              <div class="join" role="group" aria-label="Trend window">
                <.link
                  :for={w <- [10, 20, 50]}
                  id={"trend-window-#{w}"}
                  patch={profile_path(@player.id, table: @table_size, trend_window: w)}
                  class={[
                    "btn btn-sm join-item",
                    if(@trend_window == w, do: "btn-primary", else: "btn-ghost")
                  ]}
                >
                  {w}
                </.link>
              </div>
            </div>

            <div class="mt-4">
              <.placement_chart
                id="placement-chart"
                points={@trend_points}
                player_count={@table_size}
              />
            </div>
          </div>
        </section>

        <section id="player-games-section" class="space-y-4">
          <h2 class="text-xl font-semibold">Recent games</h2>

          <div id="player-games" phx-update="stream" class="space-y-3">
            <div
              id="player-games-empty"
              class="hidden only:block py-10 text-center text-sm text-base-content/60 border border-dashed border-base-300 rounded-box"
            >
              No games recorded for this filter yet.
            </div>
            <div :for={{dom_id, game} <- @streams.games} id={dom_id}>
              <.game_card game={game} highlight_player_id={@player.id} show_leaderboard />
            </div>
          </div>
        </section>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".FocusNameInput">
        export default {
          mounted() {
            this.el.focus()
          }
        }
      </script>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: "Player", name_form: nil, can_manage: false)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    player = fetch_player!(params["id"])
    stats4 = Records.get_player_table_stats(player.id, 4)
    stats3 = Records.get_player_table_stats(player.id, 3)
    default_table = default_table_size(stats4, stats3)
    table_size = parse_table_size(params["table"], default_table)
    trend_window = parse_trend_window(params["trend_window"])
    stats = if table_size == 4, do: stats4, else: stats3

    games =
      Records.list_player_games(player.id, player_count: table_size, limit: @recent_games_limit)

    trend_games =
      Records.list_player_games(player.id, player_count: table_size, limit: trend_window)

    ratings = %{
      4 => Ratings.current_ratings([player.id], 4) |> Map.get(player.id),
      3 => Ratings.current_ratings([player.id], 3) |> Map.get(player.id)
    }

    snapshot = Records.get_player_leaderboard_snapshot(player.id)
    can_manage = can_manage?(socket.assigns.current_player, player)

    {:noreply,
     socket
     |> assign(
       page_title: "#{player.name} · Profile",
       player: player,
       name_form: nil,
       can_manage: can_manage,
       table_size: table_size,
       trend_window: trend_window,
       stats: stats,
       rating: ratings[table_size],
       ratings: ratings,
       snapshot: snapshot,
       history: Ratings.rating_history(player.id, table_size),
       trend_points: build_trend_points(trend_games, player.id),
       meta_tags: build_meta_tags(player, ratings, snapshot)
     )
     |> stream(:games, games, reset: true)}
  end

  @impl true
  def handle_event("edit-name", _params, socket) do
    if manage_name?(socket) do
      {:noreply, assign(socket, :name_form, name_form(socket.assigns.player))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("validate-name", %{"player" => player_params}, socket) do
    if manage_name?(socket) do
      changeset = Player.name_changeset(socket.assigns.player, player_params)
      {:noreply, assign(socket, :name_form, to_form(changeset, action: :validate))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("save-name", %{"player" => player_params}, socket) do
    with true <- manage_name?(socket),
         {:ok, player} <- Records.rename_player(socket.assigns.player, player_params) do
      {:noreply,
       socket
       |> assign(
         player: player,
         page_title: "#{player.name} · Profile",
         name_form: nil,
         meta_tags: build_meta_tags(player, socket.assigns.ratings, socket.assigns.snapshot)
       )}
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :name_form, to_form(changeset, action: :validate))}

      false ->
        {:noreply, socket}
    end
  end

  def handle_event("cancel-name", _params, socket) do
    {:noreply, assign(socket, :name_form, nil)}
  end

  defp name_form(player) do
    player
    |> Player.name_changeset(%{name: player.name})
    |> to_form()
  end

  # Single rename policy: you may edit your own display name, and club admins
  # may edit anyone's. Authorization lives in the event gates; the template
  # reads the precomputed @can_manage assign.
  defp can_manage?(%{id: id}, %{id: id}), do: true
  defp can_manage?(current_player, _target), do: Records.admin?(current_player)

  defp manage_name?(socket) do
    can_manage?(socket.assigns.current_player, socket.assigns.player)
  end

  defp fetch_player!(id) when is_binary(id) do
    case Integer.parse(id) do
      {int_id, ""} when int_id > 0 ->
        Records.get_player!(int_id)

      _ ->
        raise Ecto.NoResultsError, queryable: Player
    end
  end

  defp parse_table_size("3", _default), do: 3
  defp parse_table_size("4", _default), do: 4
  defp parse_table_size(_, default), do: default

  defp parse_trend_window("10"), do: 10
  defp parse_trend_window("50"), do: 50
  defp parse_trend_window(_), do: 20

  defp default_table_size(stats4, stats3) do
    if stats4.games == 0 and stats3.games > 0, do: 3, else: 4
  end

  defp build_trend_points(games, player_id) do
    games
    |> Enum.reverse()
    |> Enum.flat_map(fn game ->
      case Enum.find(game.scores, &(&1.player_id == player_id)) do
        nil ->
          []

        score ->
          rank = score.rank || points_rank(game, player_id)

          [
            %{
              game_id: game.id,
              played_at: game.played_at,
              rank: rank,
              points: score.points,
              starred: rank == 1 and score.points >= star_threshold(game)
            }
          ]
      end
    end)
  end

  defp points_rank(game, player_id) do
    game.scores
    |> Enum.sort_by(& &1.points, :desc)
    |> Enum.find_index(&(&1.player_id == player_id))
    |> Kernel.+(1)
  end

  defp star_threshold(game) do
    ruleset = game.leaderboard && Ruleset.get(game.leaderboard.ruleset)
    default = if game.player_count == 3, do: 35_000, else: 25_000

    target =
      cond do
        is_nil(ruleset) -> default
        game.player_count == 3 -> ruleset.target_score_3p || default
        true -> ruleset.target_score_4p || default
      end

    2 * target
  end

  defp profile_path(player_id, opts) do
    params =
      %{}
      |> put_param("table", opts[:table], nil)
      |> put_param("trend_window", opts[:trend_window], 20)

    if map_size(params) == 0 do
      ~p"/players/#{player_id}"
    else
      ~p"/players/#{player_id}?#{params}"
    end
  end

  defp put_param(map, _key, value, default) when value == default, do: map
  defp put_param(map, key, value, _default), do: Map.put(map, key, value)

  defp build_meta_tags(player, ratings, snapshot) do
    description =
      [rating_line(ratings), board_lines(snapshot)]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n")

    tags = [
      %{property: "og:type", content: "profile"},
      %{property: "og:title", content: player.name},
      %{property: "og:url", content: url(~p"/players/#{player.id}")}
    ]

    if description == "" do
      tags
    else
      tags ++ [%{property: "og:description", content: description}]
    end
  end

  defp rating_line(ratings) do
    parts =
      [{4, "四"}, {3, "三"}]
      |> Enum.flat_map(fn {pc, symbol} ->
        case Map.get(ratings, pc) do
          nil -> []
          rating -> ["#{symbol} #{display_skill(rating)}"]
        end
      end)

    if parts == [], do: nil, else: Enum.join(parts, " · ")
  end

  defp board_lines(nil), do: nil

  defp board_lines(%{leaderboard: lb, boards: boards}) do
    parts =
      [{4, "四"}, {3, "三"}]
      |> Enum.flat_map(fn {pc, symbol} ->
        case Map.get(boards, pc) do
          nil ->
            []

          standing ->
            [
              "    #{symbol} ##{standing.rank} (#{format_signed(standing.score)} / #{format_half(standing.hanchan)} hanchan)"
            ]
        end
      end)

    if parts == [], do: nil, else: Enum.join([lb.name | parts], "\n")
  end

  defp format_signed(value) do
    rounded = Float.round(value, 1)

    cond do
      rounded > 0 -> "+#{:erlang.float_to_binary(rounded, decimals: 1)}"
      rounded < 0 -> :erlang.float_to_binary(rounded, decimals: 1)
      true -> "0.0"
    end
  end

  defp format_half(value) do
    if value == trunc(value) do
      Integer.to_string(trunc(value))
    else
      :erlang.float_to_binary(value, decimals: 1)
    end
  end
end
