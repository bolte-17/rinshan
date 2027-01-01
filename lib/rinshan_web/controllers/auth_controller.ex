defmodule RinshanWeb.AuthController do
  use RinshanWeb, :controller

  require Logger

  alias Rinshan.{Discord, Records}
  alias RinshanWeb.Auth

  @doc "Redirects to Discord's authorize endpoint with a fresh state nonce."
  def new(conn, _params) do
    unless Discord.configured?() do
      conn
      |> put_flash(:error, "Discord sign-in is not configured on this server.")
      |> redirect(to: ~p"/")
    else
      state = Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false)

      conn
      |> Auth.put_oauth_state(state)
      |> redirect(external: Discord.authorize_url(state))
    end
  end

  @doc """
  Consumes the OAuth callback: validates state, exchanges the code for the
  Discord identity, and resolves the owning player. Unknown identities are
  rejected without creating records (registry stays authoritative).
  """
  def callback(conn, %{"code" => code, "state" => state}) do
    {valid?, conn} = Auth.validate_oauth_state(conn, state)

    cond do
      not valid? ->
        deny(conn, "That sign-in attempt was invalid or expired. Please try again.")

      not Discord.configured?() ->
        deny(conn, "Discord sign-in is not configured on this server.")

      true ->
        with {:ok, %{uid: uid, username: username}} <- Discord.fetch_identity(code),
             {:ok, player} <- Records.authenticate_player(uid, username) do
          conn
          |> Auth.log_in(player)
          |> put_flash(:info, "Signed in as #{player.name}.")
          |> redirect(to: ~p"/")
        else
          {:error, :not_found} ->
            deny(
              conn,
              "No player in the records matches that Discord account. " <>
                "Ask an officer to add you via the registry sheet."
            )

          {:error, reason} ->
            Logger.warning("[Auth] Discord identity exchange failed: #{inspect(reason)}")
            deny(conn, "Discord sign-in failed. Please try again.")
        end
    end
  end

  def callback(conn, _params) do
    deny(conn, "Discord sign-in was cancelled.")
  end

  @doc "Signs out by dropping the session."
  def delete(conn, _params) do
    conn
    |> Auth.log_out()
    |> put_flash(:info, "Signed out.")
    |> redirect(to: ~p"/")
  end

  defp deny(conn, message) do
    conn
    |> put_flash(:error, message)
    |> redirect(to: ~p"/")
  end
end
