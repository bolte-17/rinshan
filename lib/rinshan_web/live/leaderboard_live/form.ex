defmodule RinshanWeb.LeaderboardLive.Form do
  use RinshanWeb, :live_view

  alias Rinshan.Records
  alias Rinshan.Records.Leaderboard

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        {@page_title}
        <:subtitle>Use this form to manage leaderboard records in your database.</:subtitle>
      </.header>

      <.form for={@form} id="leaderboard-form" phx-change="validate" phx-submit="save">
        <.input field={@form[:name]} type="text" label="Name" />
        <.input field={@form[:sheets_id]} type="text" label="Sheets ID" />
        <.input
          field={@form[:ruleset]}
          type="select"
          label="Ruleset"
          options={
            Ecto.Enum.values(Rinshan.Records.Leaderboard, :ruleset)
            |> Enum.map(&{&1 |> to_string |> Recase.to_title(), &1})
          }
        />
        <footer>
          <.button phx-disable-with="Saving..." variant="primary">Save Leaderboard</.button>
          <.button navigate={return_path(@return_to, @leaderboard)}>Cancel</.button>
        </footer>
      </.form>
    </Layouts.app>
    """
  end

  @impl true
  def mount(params, _session, socket) do
    {:ok,
     socket
     |> assign(:return_to, return_to(params["return_to"]))
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp return_to("show"), do: "show"
  defp return_to(_), do: "index"

  defp apply_action(socket, :edit, %{"id" => id}) do
    leaderboard = Records.get_leaderboard!(id)

    socket
    |> assign(:page_title, "Edit Leaderboard")
    |> assign(:leaderboard, leaderboard)
    |> assign(:form, to_form(Records.change_leaderboard(leaderboard)))
  end

  defp apply_action(socket, :new, _params) do
    leaderboard = %Leaderboard{}

    socket
    |> assign(:page_title, "New Leaderboard")
    |> assign(:leaderboard, leaderboard)
    |> assign(:form, to_form(Records.change_leaderboard(leaderboard)))
  end

  @impl true
  def handle_event("validate", %{"leaderboard" => leaderboard_params}, socket) do
    changeset = Records.change_leaderboard(socket.assigns.leaderboard, leaderboard_params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"leaderboard" => leaderboard_params}, socket) do
    save_leaderboard(socket, socket.assigns.live_action, leaderboard_params)
  end

  defp save_leaderboard(socket, :edit, leaderboard_params) do
    case Records.update_leaderboard(socket.assigns.leaderboard, leaderboard_params) do
      {:ok, leaderboard} ->
        {:noreply,
         socket
         |> put_flash(:info, "Leaderboard updated successfully")
         |> push_navigate(to: return_path(socket.assigns.return_to, leaderboard))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_leaderboard(socket, :new, leaderboard_params) do
    case Records.create_leaderboard(leaderboard_params) do
      {:ok, leaderboard} ->
        {:noreply,
         socket
         |> put_flash(:info, "Leaderboard created successfully")
         |> push_navigate(to: return_path(socket.assigns.return_to, leaderboard))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp return_path("index", _leaderboard), do: ~p"/leaderboards"
  defp return_path("show", leaderboard), do: ~p"/leaderboards/#{leaderboard}"
end
