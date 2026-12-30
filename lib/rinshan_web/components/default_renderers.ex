defmodule RinshanWeb.DefaultRenderers do
  use RinshanWeb, :html

  alias Rinshan.Records

  defimpl Phoenix.HTML.Safe, for: [Records.Leaderboard, Records.Player] do
    def to_iodata(%{id: _id, __struct__: _struct_name, name: _name} = assigns) do
      ~H"""
      <.link
        class="link link-primary"
        navigate={
        "/#{struct_name(assigns)}s/#{@id}"
      }
      >
        {@name}
      </.link>
      """
      |> Phoenix.HTML.Safe.to_iodata()
    end
  end

  defimpl Phoenix.HTML.Safe, for: Records.Ruleset do
    def to_iodata(%Records.Ruleset{name: "QCR 2027"} = assigns) do
      ~H"""
      <.link
        class="link link-primary"
        navigate="/ruleset"
      >
        {@name}
      </.link>
      """
      |> Phoenix.HTML.Safe.to_iodata()
    end

    def to_iodata(%Records.Ruleset{name: "QCR 2026"} = assigns) do
      ~H"""
      <.link
        class="link link-primary"
        navigate="/ruleset-2026"
      >
        {@name}
      </.link>
      """
      |> Phoenix.HTML.Safe.to_iodata()
    end

    def to_iodata(%Records.Ruleset{name: "QCR 2025"} = assigns) do
      ~H"""
      <.link
        class="link link-primary"
        navigate="/ruleset-2025"
      >
        {@name}
      </.link>
      """
      |> Phoenix.HTML.Safe.to_iodata()
    end

    def to_iodata(%Records.Ruleset{name: _} = assigns) do
      ~H"""
      <span>{@name}</span>
      """
      |> Phoenix.HTML.Safe.to_iodata()
    end
  end
end
