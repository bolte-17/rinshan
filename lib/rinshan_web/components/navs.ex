defmodule RinshanWeb.Navs do
  alias RinshanWeb.Components

  use RinshanWeb, :html
  use Gettext, backend: RinshanWeb.Gettext

  attr :current_player, :map, default: nil, doc: "the signed-in player, if any"

  def navbar(assigns) do
    ~H"""
    <div class="navbar text-primary">
      <div class="navbar-start w-auto shrink-0">
        <div class="dropdown">
          <div tabindex="0" role="button" class="btn btn-ghost lg:hidden">
            <svg
              xmlns="http://www.w3.org/2000/svg"
              class="h-5 w-5"
              fill="none"
              viewBox="0 0 24 24"
              stroke="currentColor"
            >
              <path
                stroke-linecap="round"
                stroke-linejoin="round"
                stroke-width="2"
                d="M4 6h16M4 12h8m-8 6h16"
              />
            </svg>
          </div>
          <.nav_links
            id="nav-links-full"
            tabindex="-1"
            class="menu menu-sm dropdown-content bg-base-100 rounded-box z-1 mt-3 w-52 p-2 shadow"
          />
        </div>
        <a href="/" class="flex items-center gap-2">
          <img src={~p"/images/logo.svg"} width="36" />
        </a>
      </div>
      <div class="navbar-end hidden lg:flex lg:w-auto lg:flex-1">
        <.nav_links
          id="nav-links-menu"
          class="flex flex-row flex-nowrap items-center px-1 space-x-5"
        />
      </div>
      <.account_menu current_player={@current_player} />
    </div>
    """
  end

  attr :current_player, :map, default: nil

  defp account_menu(assigns) do
    ~H"""
    <div
      :if={@current_player || Rinshan.Discord.configured?()}
      id="navbar-account"
      class="dropdown dropdown-end ml-auto lg:ml-2 shrink-0"
    >
      <%= if @current_player do %>
        <div
          id="account-menu-trigger"
          tabindex="0"
          role="button"
          aria-label="Account menu"
          aria-haspopup="menu"
          class="btn btn-ghost px-2"
        >
          <.icon name="hero-user-circle-solid" />
        </div>
        <ul
          id="account-menu"
          tabindex="-1"
          class="dropdown-content z-50 -mt-1.5 flex w-max min-w-32 max-w-64 flex-col gap-0.5 rounded-lg border border-base-300 bg-base-100 p-1 shadow-lg"
        >
          <li>
            <.link
              navigate={~p"/players/#{@current_player.id}"}
              class="link link-hover block px-2.5 py-1.5 text-left text-sm font-medium text-primary"
            >
              {@current_player.name}
            </.link>
          </li>
          <li>
            <.link
              href={~p"/auth/discord/delete"}
              method="delete"
              class="link link-hover block px-2.5 py-1.5 text-left text-sm font-medium text-primary"
            >
              Sign out
            </.link>
          </li>
        </ul>
      <% else %>
        <.link
          id="navbar-sign-in"
          href={~p"/auth/discord/new"}
          class="btn btn-ghost gap-1.5 px-3 text-primary whitespace-nowrap"
        >
          <i class="fa-brands fa-discord" aria-hidden="true"></i> <span>Sign in</span>
        </.link>
      <% end %>
    </div>
    """
  end

  attr :id, :string, default: nil
  attr :class, :string, default: nil
  attr :tabindex, :string, default: nil

  defp nav_links(assigns) do
    ~H"""
    <ul
      phx-hook=".ActiveLinks"
      class={["whitespace-nowrap", @class]}
      {assigns_to_attributes(assigns, [:class])}
    >
      <li><.link navigate="/" class="link link-hover">Home</.link></li>
      <li>
        <.link navigate="/leaderboards" class="link link-hover">Leaderboard</.link>
      </li>
      <li :for={page <- RinshanWeb.StaticPages.all_pages()} :if={page.navlink > 0}>
        <.link
          navigate={"/#{page.route}"}
          class="link link-hover capitalize"
        >{page.title}</.link>
      </li>
      <li>
        <Components.social_link social="discord" class="link link-hover">
          Join Us
        </Components.social_link>
      </li>
    </ul>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ActiveLinks">
      export default {
        mounted() {
          for (const li of this.el.querySelectorAll("a[href]")) {
            if (li.getAttribute("href") === window.location.pathname) {
              li.classList.add("font-bold")
            }
          }
        }
      }
    </script>
    """
  end

  def footer(assigns) do
    assigns =
      assigns
      |> Map.put_new_lazy(:socials, fn ->
        Application.get_env(:rinshan, :site).data.socials |> Map.values()
      end)

    ~H"""
    <footer class="footer footer-horizontal footer-center bg-primary text-primary-content rounded p-4 gap-y-2 mt-8">
      <nav class="grid grid-flow-col gap-4 text-base">
        <.link navigate={~p"/events"} class="link link-hover">{gettext("Events")}</.link>
        <.link navigate={~p"/membership"} class="link link-hover">{gettext("Membership")}</.link>
        <Components.social_link social="discord">{gettext("Join Us")}</Components.social_link>
      </nav>
      <nav class="grid grid-flow-col gap-4 text-2xl">
        <.link
          :for={%{url: url, icon: icon} <- @socials}
          href={url}
        >
          <i class={icon} />
        </.link>
      </nav>
      <aside class="grid-flow-col items-center">
        <Components.logo class="bg-white rounded-full" />
        <.copyright_notice />
      </aside>
    </footer>
    """
  end

  defp copyright_notice(assigns) do
    ~H"""
    <p>&copy; 2024 - {Date.utc_today().year} {gettext("Queen City Riichi")}</p>
    """
  end
end
