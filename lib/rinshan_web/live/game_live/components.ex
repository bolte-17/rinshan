defmodule RinshanWeb.GameLive.Components do
  use RinshanWeb, :html
  alias Rinshan.Records.{Game, Ratings}

  attr :game, Game
  attr :highlight_player_id, :integer, default: nil
  attr :show_leaderboard, :boolean, default: false

  def game_card(assigns) do
    assigns =
      assign(assigns, :skill_changes, Ratings.game_rating_deltas(assigns.game))

    ~H"""
    <div class="card card-sm">
      <div class="card-body">
        <div class="card-title flex gap-2 flex-col-reverse sm:flex-row sm:items-center justify-between">
          <div class="flex flex-wrap items-baseline gap-x-3 gap-y-0.5">
            <span>{display_game_mode(@game)}</span>
            <.link
              :if={@show_leaderboard and @game.leaderboard}
              navigate={~p"/leaderboards/#{Recase.to_kebab(@game.leaderboard.name)}"}
              class="link link-hover text-primary text-xs font-normal no-underline hover:underline"
            >
              {@game.leaderboard.name}
            </.link>
          </div>
          <span class="text-xs font-normal text-base-content/60">
            <.timestamp datetime={@game.played_at |> DateTime.shift_zone!("America/New_York")} />
          </span>
        </div>
        <div class="grid sm:grid-cols-2 sm:grid-rows-2 sm:grid-flow-col justify-center-safe gap-2">
          <div
            :for={
              {score, idx} <-
                @game.scores |> Enum.sort_by(& &1.points, :desc) |> Enum.with_index(1)
            }
            id={"game-#{@game.id}-player-#{score.player_id}"}
            class={[
              "flex px-2 py-0.5 gap-2 rounded-lg w-64 sm:w-auto items-center",
              highlighted?(score, @highlight_player_id) &&
                "bg-primary/15 ring-1 ring-inset ring-primary/40",
              !highlighted?(score, @highlight_player_id) && "bg-gray-200/50"
            ]}
          >
            <span class="w-6 shrink-0">{ordinal(idx)}</span>
            <span class="truncate">
              <.link
                navigate={~p"/players/#{score.player.id}?table=#{@game.player_count}"}
                class={[
                  "link link-hover no-underline hover:underline hover:text-primary",
                  highlighted?(score, @highlight_player_id) && "font-semibold"
                ]}
              >
                {score.player.name}
              </.link>
              <%= if skill = Map.get(@skill_changes, score.player_id) do %>
                <span class="text-base-content/60">({display_skill(skill.rating)})</span>
                <span :if={skill.delta} class={skill_delta_class(skill.delta)}>
                  {display_skill_delta(skill.delta)}
                </span>
              <% end %>
            </span>
            <span class="flex-grow text-right tabular-nums">{score.points}</span>
            <span
              id={"game-#{@game.id}-player-#{score.player_id}-final"}
              class={[
                "w-8 shrink-0 text-right tabular-nums",
                tooltip_class(score_breakdown(score))
              ]}
              title={score_breakdown(score)}
            >
              {score.plus_minus_tenths / 10.0}
            </span>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp highlighted?(score, highlight_player_id) do
    not is_nil(highlight_player_id) and score.player_id == highlight_player_id
  end

  # Additive breakdown of the shown final: raw before oka/uma, then the
  # applied oka/uma, then the chombo penalty. The uma term is always
  # included, even as 0.0, so a two-term string is always raw + uma and
  # can never be mistaken for one ending in a chombo penalty; a zero
  # chombo is hidden. Raw is derived from the final so the terms always
  # sum to the displayed number.
  defp score_breakdown(%{uma: uma, penalty: penalty} = score) do
    uma = uma || 0
    penalty = penalty || 0

    if uma == 0 and penalty == 0 do
      nil
    else
      raw = score.plus_minus_tenths / 10.0 - uma - penalty
      terms = if(penalty == 0, do: [raw, uma], else: [raw, uma, penalty])
      join_terms(terms)
    end
  end

  defp join_terms([first | rest]) do
    Enum.reduce(rest, fmt(first), fn term, acc ->
      acc <> if(term < 0, do: " - ", else: " + ") <> fmt(abs(term))
    end)
  end

  defp fmt(term) when is_integer(term), do: fmt(term * 1.0)
  defp fmt(term) when is_float(term), do: Float.to_string(Float.round(term, 1))

  defp tooltip_class(nil), do: nil
  defp tooltip_class(_text), do: "underline decoration-dotted underline-offset-4 cursor-help"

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
