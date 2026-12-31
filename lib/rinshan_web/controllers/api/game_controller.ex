defmodule RinshanWeb.API.GameController do
  use RinshanWeb, :controller

  alias Rinshan.Records
  alias RinshanWeb.ErrorHelpers

  @game_fields [:id, :leaderboard_id, :player_count, :rounds, :leftover_points, :played_at]
  @score_fields [:id, :player_id, :seat, :points, :penalty, :rank, :uma, :plus_minus_tenths]

  def create(conn, %{"leaderboard_slug" => slug} = params) do
    game_params = extract_game_params(params)

    with %Records.Leaderboard{} = leaderboard <- Records.get_leaderboard_by_slug(slug),
         {:ok, game} <- Records.record_game(leaderboard, game_params) do
      data =
        game
        |> Map.take(@game_fields)
        |> Map.put(:scores, Enum.map(game.scores, &Map.take(&1, @score_fields)))

      conn
      |> put_status(:created)
      |> json(%{data: data})
    else
      nil ->
        conn
        |> put_status(:not_found)
        |> json(%{errors: %{detail: "Leaderboard not found"}})

      {:error, %Ecto.Changeset{} = changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: ErrorHelpers.changeset_errors(changeset)})
    end
  end

  defp extract_game_params(%{"game" => game}) when is_map(game), do: game
  defp extract_game_params(%{"game" => _}), do: %{}
  defp extract_game_params(params), do: Map.delete(params, "leaderboard_slug")
end
