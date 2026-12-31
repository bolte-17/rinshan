defmodule RinshanWeb.GameLive.Components do
  use RinshanWeb, :html
  alias Rinshan.Records.{Game, Ratings}

  attr :game, Game

  def game_card(assigns) do
    assigns =
      assign(assigns, :skill_changes, Ratings.game_rating_deltas(assigns.game))

    ~H"""
    <div class="card card-sm">
      <div class="card-body">
        <div class="card-title flex gap-0 flex-col-reverse sm:flex-row justify-between">
          <span>{"#{display_game_mode(@game)}"}</span>
          <.timestamp datetime={@game.played_at |> DateTime.shift_zone!("America/New_York")} />
        </div>
        <div class="grid sm:grid-cols-2 sm:grid-rows-2 sm:grid-flow-col justify-center-safe gap-2">
          <div
            :for={
              {score, idx} <-
                @game.scores |> Enum.sort_by(& &1.points, :desc) |> Enum.with_index(1)
            }
            class="flex px-2 gap-2 rounded-lg bg-gray-200/50 w-64 sm:w-auto"
          >
            <span class="w-6">{ordinal(idx)}</span>
            <span class="truncate">
              {score.player.name}
              <%= if skill = Map.get(@skill_changes, score.player_id) do %>
                <span class="text-base-content/60">({display_skill(skill.rating)})</span>
                <span :if={skill.delta} class={skill_delta_class(skill.delta)}>
                  {display_skill_delta(skill.delta)}
                </span>
              <% end %>
            </span>
            <span class="flex-grow text-right">{score.points}</span>
            <span class="w-8 text-right">{score.plus_minus_tenths / 10.0}</span>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp skill_delta_class(delta) when delta > 0, do: "text-success"
  defp skill_delta_class(delta) when delta < 0, do: "text-error"
  defp skill_delta_class(_zero), do: "text-base-content/40"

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
end
