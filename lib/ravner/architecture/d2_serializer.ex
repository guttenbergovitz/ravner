defmodule Ravner.Architecture.D2Serializer do
  @moduledoc """
  Serializes a `Ravner.Architecture.TopologyGraph` into a clean, readable
  [D2](https://d2lang.com) diagram suitable for pasting into Confluence,
  engineering docs, or D2 Studio.
  """

  alias Ravner.Architecture.TopologyGraph
  alias Ravner.Inventory.Application

  @doc """
  Builds and serializes the topology graph for an application into D2 syntax.
  """
  @spec serialize_application(Application.t() | integer() | String.t()) :: String.t()
  def serialize_application(app_or_id) do
    app_or_id
    |> TopologyGraph.build_for_application()
    |> serialize_graph()
  end

  @doc """
  Serializes an already-built `TopologyGraph` map into D2 syntax.
  """
  @spec serialize_graph(TopologyGraph.graph()) :: String.t()
  def serialize_graph(%{application: app, nodes: nodes, edges: edges}) do
    header = [
      "# Ravner Application Topology — #{sanitize(app.name)} (#{app.criticality})",
      "direction: right",
      ""
    ]

    node_lines =
      Enum.map(nodes, fn node ->
        id = d2_id(node.id)
        label = sanitize("#{node.label}\\n[#{node.subtitle}]")
        shape = d2_shape(node.kind)
        "#{id}: \"#{label}\" {\n  shape: #{shape}\n}"
      end)

    edge_lines =
      Enum.map(edges, fn edge ->
        src = d2_id(edge.source)
        dst = d2_id(edge.target)
        lbl = sanitize(edge.label)

        if edge.style == "dashed" do
          "#{src} -> #{dst}: \"#{lbl}\" { style.stroke-dash: 4 }"
        else
          "#{src} -> #{dst}: \"#{lbl}\""
        end
      end)

    Enum.join(header ++ node_lines ++ [""] ++ edge_lines, "\n")
  end

  defp d2_id(raw_id) do
    raw_id
    |> to_string()
    |> String.replace(~r/[^a-zA-Z0-9_]/, "_")
  end

  defp d2_shape("datastore"), do: "cylinder"
  defp d2_shape("person"), do: "person"
  defp d2_shape("external_service"), do: "cloud"
  defp d2_shape("domain"), do: "hexagon"
  defp d2_shape("infrastructure_node"), do: "diamond"
  defp d2_shape(_), do: "rectangle"

  defp sanitize(nil), do: ""

  defp sanitize(str) do
    str
    |> to_string()
    |> String.replace("\"", "'")
    |> String.replace("\n", " ")
  end
end
