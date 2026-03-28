defmodule RinshanWeb.Router do
  use RinshanWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RinshanWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", RinshanWeb do
    pipe_through :browser

    get "/", PageController, :home

    live "/leaderboards", LeaderboardLive.Index, :index
    # live "/leaderboards/new", LeaderboardLive.Form, :new
    live "/leaderboards/:leaderboard_slug", LeaderboardLive.Index, :index
    # live "/leaderboards/:id/edit", LeaderboardLive.Form, :edit

    # live "/players", PlayerLive.Index, :index
    # live "/players/new", PlayerLive.Form, :new
    # live "/players/:id", PlayerLive.Show, :show
    # live "/players/:id/edit", PlayerLive.Form, :edit

    # live "/games", GameLive.Index, :index
    # live "/games/new", GameLive.Form, :new
    # live "/games/:id", GameLive.Show, :show
    # live "/games/:id/edit", GameLive.Form, :edit

    for route <- RinshanWeb.StaticPages.routes() do
      get "/#{route}", PageController, :static_page,
        as: route,
        assigns: RinshanWeb.StaticPages.get_page(route) |> Map.delete(:__struct__)
    end
  end

  # Other scopes may use custom stacks.
  # scope "/api", RinshanWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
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
      # forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
