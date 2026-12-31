defmodule RinshanWeb.Plugs.APIAuth do
  @moduledoc """
  Authenticates API requests with a bearer token configured under
  `config :rinshan, :api_auth, token: ...` (env `RINSHAN_API_TOKEN`).
  """

  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]

  def init(opts), do: opts

  def call(conn, _opts) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         expected when is_binary(expected) and expected != "" <- api_token(),
         true <- Plug.Crypto.secure_compare(token, expected) do
      conn
    else
      _ ->
        conn
        |> put_status(:unauthorized)
        |> json(%{errors: %{detail: "Unauthorized"}})
        |> halt()
    end
  end

  defp api_token do
    :rinshan
    |> Application.get_env(:api_auth, [])
    |> Keyword.get(:token)
  end
end
