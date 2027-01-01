defmodule Rinshan.Discord do
  @moduledoc """
  Discord OAuth2 login client (`identify` scope only).

  Configured through `config :rinshan, :discord_oauth` with `:client_id`
  and `:client_secret` (see `docs/secrets.md`). When either is missing the
  sign-in UI hides itself and the endpoints refuse to start a flow. Tests
  inject `:req_opts` (notably `:adapter`) into every request.

  Access tokens are never persisted: identity is extracted once during the
  callback and the player row's snowflake carries all future logins.
  """

  @authorize_endpoint "https://discord.com/oauth2/authorize"
  @token_endpoint "https://discord.com/api/v10/oauth2/token"
  @user_endpoint "https://discord.com/api/v10/users/@me"
  @callback_path "/auth/discord/callback"

  @doc "Whether the credentials required to run the login flow are present."
  def configured? do
    opts = config()

    is_binary(opts[:client_id]) and opts[:client_id] != "" and
      is_binary(opts[:client_secret]) and opts[:client_secret] != ""
  end

  @doc "The registered redirect URI, derived from the endpoint's public URL."
  def redirect_uri, do: RinshanWeb.Endpoint.url() <> @callback_path

  @doc "The Discord authorize URL that starts a login with the given state nonce."
  def authorize_url(state) do
    params =
      URI.encode_query(%{
        "client_id" => config()[:client_id],
        "redirect_uri" => redirect_uri(),
        "response_type" => "code",
        "scope" => "identify",
        "state" => state,
        "prompt" => "consent"
      })

    @authorize_endpoint <> "?" <> params
  end

  @doc """
  Exchanges an authorization `code` for the user's Discord identity:
  `{:ok, %{uid: integer(), username: String.t()}}` where `:uid` is the
  snowflake (stored as `players.discord_uid`) and `:username` the bare
  lowercase handle. Errors are atoms/tuples safe to log.
  """
  def fetch_identity(code) do
    with {:ok, token} <- exchange_token(code),
         {:ok, %{"id" => id, "username" => username}}
         when is_binary(id) and is_binary(username) <- fetch_user(token),
         {uid, ""} <- Integer.parse(id) do
      {:ok, %{uid: uid, username: username}}
    else
      {:error, reason} -> {:error, reason}
      other -> {:error, {:bad_identity, other}}
    end
  end

  defp exchange_token(code) do
    form = %{
      "client_id" => config()[:client_id],
      "client_secret" => config()[:client_secret],
      "grant_type" => "authorization_code",
      "code" => code,
      "redirect_uri" => redirect_uri()
    }

    case Req.post(Keyword.merge(req_opts(), url: @token_endpoint, form: form)) do
      {:ok, %Req.Response{status: 200, body: %{"access_token" => token}}} when is_binary(token) ->
        {:ok, token}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:token_exchange, status}}

      {:error, reason} ->
        {:error, {:token_exchange, reason}}
    end
  end

  defp fetch_user(token) do
    opts = [url: @user_endpoint, headers: %{"authorization" => "Bearer " <> token}]

    case Req.get(Keyword.merge(req_opts(), opts)) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) -> {:ok, body}
      {:ok, %Req.Response{status: status}} -> {:error, {:user_fetch, status}}
      {:error, reason} -> {:error, {:user_fetch, reason}}
    end
  end

  defp req_opts, do: Keyword.get(config(), :req_opts, [])
  defp config, do: Application.get_env(:rinshan, :discord_oauth, [])
end
