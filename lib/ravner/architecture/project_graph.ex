defmodule Ravner.Architecture.ProjectGraph do
  @moduledoc """
  Builds the topology graph for a project landscape as `%{nodes, edges}`.

  Same node/edge shape as `Ravner.Architecture.TopologyGraph`, so the
  `TopologyGraph` cytoscape hook renders it without changes.
  """

  alias Ravner.Inventory.{Application, Project}

  @spec build(Project.t()) :: %{nodes: [map()], edges: [map()]}
  def build(%Project{} = project) do
    apps = list(project.applications)

    project_node = %{
      id: "project:#{project.id}",
      label: to_string(project.name),
      subtitle: format_type(project.project_type),
      kind: "project",
      layer: "governance",
      status: nil
    }

    app_parts = Enum.map(apps, &app_parts(project, &1))

    nodes = [project_node | Enum.flat_map(app_parts, & &1.nodes)]
    edges = Enum.flat_map(app_parts, & &1.edges)

    %{nodes: nodes, edges: edges}
  end

  defp app_parts(%Project{} = project, %Application{} = app) do
    app_id = "app:#{app.id}"

    app_node = %{
      id: app_id,
      label: to_string(app.name),
      subtitle: to_string(app.app_type),
      kind: "application",
      layer: "core",
      status: nil
    }

    domains = Enum.map(list(app.domains), &node("domain", &1, "domains", &1.name, nil))

    datastores =
      Enum.map(
        list(app.datastores),
        &node("datastore", &1, "infrastructure", &1.name, &1.store_type)
      )

    services =
      Enum.map(
        list(app.external_services),
        &node("external_service", &1, "dependencies", &1.name, &1.service_type)
      )

    constraints =
      Enum.map(list(app.constraints), fn c ->
        status = if c.compliance_status == "compliant", do: "healthy", else: "warning"
        node("constraint", c, "governance", c.name, c.rule_type, status)
      end)

    hosts =
      case app.hosting_environment do
        nil -> []
        h -> [node("infrastructure_node", h, "infrastructure", h.name, h.provider)]
      end

    dependents = domains ++ datastores ++ services ++ hosts ++ constraints

    %{
      nodes: [app_node | dependents],
      edges:
        [edge(project_id(project), app_id, "contains", "solid")] ++
          Enum.map(dependents, fn n -> edge(app_id, n.id, relation(n.kind), style(n.kind)) end)
    }
  end

  defp node(kind, struct, layer, name, subtitle, status \\ nil) do
    %{
      id: "#{kind}:#{struct.id}",
      label: to_string(name),
      subtitle: subtitle && to_string(subtitle),
      kind: kind,
      layer: layer,
      status: status
    }
  end

  defp edge(source, target, label, style) do
    %{
      id: "#{source}->#{target}",
      source: source,
      target: target,
      label: label,
      style: style
    }
  end

  defp project_id(%Project{id: id}), do: "project:#{id}"

  defp relation("domain"), do: "serves"
  defp relation("datastore"), do: "stores"
  defp relation("external_service"), do: "uses"
  defp relation("infrastructure_node"), do: "hosted on"
  defp relation("constraint"), do: "constrained by"

  defp style("constraint"), do: "dashed"
  defp style("domain"), do: "dashed"
  defp style(_), do: "solid"

  defp list(%Ash.NotLoaded{}), do: []
  defp list(nil), do: []
  defp list(items) when is_list(items), do: items

  defp format_type(nil), do: ""
  defp format_type(type), do: type |> to_string() |> String.replace("_", " ")
end
