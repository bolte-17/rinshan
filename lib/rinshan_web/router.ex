defmodule RinshanWeb.Router do
  use RinshanWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RinshanWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug RinshanWeb.Auth
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", RinshanWeb do
    pipe_through :browser

    get "/", PageController, :home

    get "/auth/discord/new", AuthController, :new
    get "/auth/discord/callback", AuthController, :callback
    delete "/auth/discord/delete", AuthController, :delete

    live_session :default, on_mount: {RinshanWeb.Auth, :fetch_current_player} do
      live "/leaderboards", LeaderboardLive.Index, :index
      live "/leaderboards/:leaderboard_slug", LeaderboardLive.Index, :index

      live "/players/:id", PlayerLive.Show, :show
    end

    for route <- RinshanWeb.StaticPages.routes() do
      get "/#{route}", PageController, :static_page,
        as: route,
        assigns: RinshanWeb.StaticPages.get_page(route) |> Map.delete(:__struct__)
    end
  end

  scope "/api", RinshanWeb.API do
    pipe_through [:api, RinshanWeb.Plugs.APIAuth]

    post "/leaderboards/:leaderboard_slug/games", GameController, :create
    post "/imports", ImportController, :create
  end

  # Enable LiveDashboard in development
  if Application.compile_env(:rinshan, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: RinshanWeb.Telemetry
    end
  end
end
