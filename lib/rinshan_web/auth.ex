defmodule RinshanWeb.Auth do
  @moduledoc """
  Sign-in session plumbing.

  The Discord OAuth callback (`RinshanWeb.AuthController`) stores only the
  signed-in player's id in the Plug session. `:current_player` (nil when
  signed out) reaches LiveViews through the router's `on_mount` hook and
  controller templates through the `:browser` pipeline plug.
  """

  import Plug.Conn

  alias Rinshan.Records
  alias Rinshan.Records.Player

  @session_key "player_id"
  @state_key "oauth_state"

  def init(opts), do: opts

  @doc "Pipeline plug assigning `:current_player` for controller-rendered pages."
  def call(conn, _opts) do
    assign(conn, :current_player, player_from_session(get_session(conn, @session_key)))
  end

  def log_in(conn, %Player{} = player), do: put_session(conn, @session_key, player.id)

  def log_out(conn), do: configure_session(conn, drop: true)

  @doc "Stores the CSRF/flow-mismatch `state` nonce for the OAuth redirect."
  def put_oauth_state(conn, state), do: put_session(conn, @state_key, state)

  @doc """
  True when `state` matches the stored nonce; consumes the nonce either
  way so a callback URL can only ever be redeemed once.
  """
  def validate_oauth_state(conn, state) do
    case get_session(conn, @state_key) do
      ^state when is_binary(state) -> {true, delete_session(conn, @state_key)}
      _ -> {false, delete_session(conn, @state_key)}
    end
  end

  @doc "LiveView `on_mount` hook assigning `:current_player` (nil when signed out)."
  def on_mount(:fetch_current_player, _params, session, socket) do
    player = player_from_session(session[@session_key])
    {:cont, Phoenix.Component.assign(socket, :current_player, player)}
  end

  defp player_from_session(nil), do: nil
  defp player_from_session(player_id), do: Records.get_player(player_id)
end
