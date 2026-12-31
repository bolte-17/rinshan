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
    def to_iodata(%Records.Ruleset{} = assigns) do
      ~H"""
      <.link
        class="link link-primary"
        navigate={path(@version)}
      >
        {@name}
      </.link>
      """
      |> Phoenix.HTML.Safe.to_iodata()
    end

    defp path(:wrc_2025), do: "/ruleset-wrc-2025"
    defp path(:qcr_2027), do: "/ruleset"
    defp path(:qcr_2026), do: "/ruleset-2026"
    defp path(:qcr_2025), do: "/ruleset-2025"
  end
end
