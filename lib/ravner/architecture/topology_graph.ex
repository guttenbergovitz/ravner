defmodule Ravner.Architecture.TopologyGraph do
  @moduledoc """
  Builds a canonical, 5-layer JSON-serializable topology graph for a given
  `Ravner.Inventory.Application`, enriched with live operational signals
  (active downtime, critical CVEs, active secrets) and critical-application
  readiness gaps.

  Layers:
  - `"core"` — the focal Application
  - `"governance"` — Brand, Organization, Project, PM, PO
  - `"domains"` — Mounted Domains (`mount_path`, `role`, live uptime)
  - `"repositories"` — Linked Repositories (role, live critical CVEs & active secrets)
  - `"infrastructure"` — NetworkAccess (VPN/Public), InfrastructureNodes (LB/WAF/CDN/Broker),
    HostingEnvironment, Datastores
  - `"dependencies"` — Upstream & Downstream Applications, External SaaS Services
  """

  import Ecto.Query

  alias Ravner.Domains.DomainMetadata
  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory
  alias Ravner.Inventory.{Application, InfrastructureNode}
  alias Ravner.Repo
  alias Ravner.Scans.{ProjectRepositorySecret, ProjectRepositoryVulnerability}
  alias Ravner.Uptime.DowntimeWindow

  @type graph :: %{
          application: map(),
          nodes: [map()],
          edges: [map()],
          readiness_gaps: [map()],
          stats: map()
        }

  @doc """
  Builds the complete topology graph for an application struct or ID.
  """
  @spec build_for_application(Application.t() | integer() | String.t()) :: graph()
  def build_for_application(%Application{id: id}), do: build_for_application(id)

  def build_for_application(app_id) when is_integer(app_id) or is_binary(app_id) do
    app = load_application_graph(app_id)
    app_domains = Inventory.list_application_domains(app.id)
    app_repos = Inventory.list_application_repositories(app.id)
    upstream_deps = Inventory.list_upstream_dependencies(app.id)
    downstream_deps = Inventory.list_downstream_dependencies(app.id)

    domain_ids = Enum.map(app_domains, & &1.domain_id)
    repo_ids = Enum.map(app_repos, & &1.id)

    down_domain_ids = active_downtime_domain_ids(domain_ids)
    monitored_domain_ids = monitored_domain_ids(domain_ids)
    critical_cve_counts = critical_cve_counts_by_repo(repo_ids)
    active_secret_counts = active_secret_counts_by_repo(repo_ids)

    core_node = build_core_node(app, down_domain_ids, critical_cve_counts, active_secret_counts)

    {gov_nodes, gov_edges} = build_governance_layer(app)

    {dom_nodes, dom_edges} =
      build_domains_layer(app, app_domains, down_domain_ids, monitored_domain_ids)

    {repo_nodes, repo_edges} =
      build_repositories_layer(app, app_repos, critical_cve_counts, active_secret_counts)

    {infra_nodes, infra_edges} = build_infrastructure_layer(app)
    {dep_nodes, dep_edges} = build_dependencies_layer(app, upstream_deps, downstream_deps)

    nodes =
      ([core_node] ++ gov_nodes ++ dom_nodes ++ repo_nodes ++ infra_nodes ++ dep_nodes)
      |> Enum.uniq_by(& &1.id)

    edges =
      (gov_edges ++ dom_edges ++ repo_edges ++ infra_edges ++ dep_edges)
      |> Enum.uniq_by(& &1.id)

    readiness_gaps =
      compute_readiness_gaps(
        app,
        app_domains,
        app_repos,
        down_domain_ids,
        monitored_domain_ids,
        critical_cve_counts,
        active_secret_counts
      )

    %{
      application: %{
        id: app.id,
        name: app.name,
        slug: app.slug,
        app_type: app.app_type,
        criticality: app.criticality,
        critical?: app.criticality in ["mission_critical", "tier_1"],
        code_custody: app.code_custody,
        documentation_status: app.documentation_status
      },
      nodes: nodes,
      edges: edges,
      readiness_gaps: readiness_gaps,
      stats: %{
        nodes_count: length(nodes),
        edges_count: length(edges),
        domains_count: length(app_domains),
        repositories_count: length(app_repos),
        infrastructure_count:
          length(app.infrastructure_nodes || []) + length(app.datastores || []),
        dependencies_count:
          length(upstream_deps) + length(downstream_deps) + length(app.external_services || [])
      }
    }
  end

  defp load_application_graph(app_id) do
    app = Inventory.get_application!(app_id)

    Ash.load!(
      app,
      [
        project: [
          :project_manager,
          :product_owner,
          organization: [:manager, brand: :brand_manager]
        ]
      ],
      AshRunner.auth_opts()
    )
  end

  # ── Core Application Node ───────────────────────────────────────────────────

  defp build_core_node(app, down_domain_ids, cve_counts, secret_counts) do
    has_outage? = map_size(down_domain_ids) > 0
    total_cves = cve_counts |> Map.values() |> Enum.sum()
    total_secrets = secret_counts |> Map.values() |> Enum.sum()

    status =
      cond do
        has_outage? or total_secrets > 0 -> "critical"
        total_cves > 0 or app.documentation_status == "undocumented" -> "warning"
        true -> "healthy"
      end

    %{
      id: "app:#{app.id}",
      label: app.name,
      subtitle: "#{app.app_type} · #{app.criticality}",
      kind: "application",
      layer: "core",
      status: status,
      href: "/ownership/applications/#{app.id}",
      meta: %{
        criticality: app.criticality,
        app_type: app.app_type,
        lifecycle_state: app.lifecycle_state,
        code_custody: app.code_custody,
        documentation_status: app.documentation_status,
        technical_owner:
          if(app.technical_owner,
            do: "#{app.technical_owner.first_name} #{app.technical_owner.last_name}",
            else: nil
          ),
        critical_cves: total_cves,
        active_secrets: total_secrets
      }
    }
  end

  # ── Governance Layer (Brand -> Org -> Project -> PM/PO) ─────────────────────

  defp build_governance_layer(%Application{project: nil}), do: {[], []}

  defp build_governance_layer(%Application{id: app_id, project: project}) do
    project_node = %{
      id: "project:#{project.id}",
      label: project.name,
      subtitle: "Project",
      kind: "project",
      layer: "governance",
      status: "neutral",
      href: "/ownership/projects/#{project.id}",
      meta: %{slug: project.slug}
    }

    base_edges = [edge("project:#{project.id}", "app:#{app_id}", "owns", "governance", "dashed")]

    {org_nodes, org_edges} = build_org_and_brand(project)
    {people_nodes, people_edges} = build_project_owners(project)

    {[project_node | org_nodes ++ people_nodes], base_edges ++ org_edges ++ people_edges}
  end

  defp build_org_and_brand(%{organization: nil}), do: {[], []}

  defp build_org_and_brand(%{id: project_id, organization: org}) do
    org_node = %{
      id: "org:#{org.id}",
      label: org.name,
      subtitle: "Organization",
      kind: "organization",
      layer: "governance",
      status: "neutral",
      href: "/ownership/organizations/#{org.id}",
      meta: %{type: to_string(org.type), manager: person_name(org.manager)}
    }

    org_edge = edge("org:#{org.id}", "project:#{project_id}", "contains", "governance", "dashed")

    case org.brand do
      nil ->
        {[org_node], [org_edge]}

      brand ->
        brand_node = %{
          id: "brand:#{brand.id}",
          label: brand.name,
          subtitle: "Brand",
          kind: "brand",
          layer: "governance",
          status: "neutral",
          href: "/ownership/brands/#{brand.id}",
          meta: %{brand_manager: person_name(brand.brand_manager)}
        }

        brand_edge = edge("brand:#{brand.id}", "org:#{org.id}", "brand", "governance", "dashed")
        {[brand_node, org_node], [brand_edge, org_edge]}
    end
  end

  defp build_project_owners(project) do
    pm_pair = build_owner_node(project.project_manager, "PM", project.id)
    po_pair = build_owner_node(project.product_owner, "PO", project.id)

    {nodes, edges} =
      [pm_pair, po_pair]
      |> Enum.reject(&is_nil/1)
      |> Enum.unzip()

    {nodes, edges}
  end

  defp build_owner_node(nil, _role, _project_id), do: nil

  defp build_owner_node(person, role_label, project_id) do
    node_id = "person:#{person.id}:#{String.downcase(role_label)}"

    node = %{
      id: node_id,
      label: person_name(person),
      subtitle: "#{role_label} · #{person.email || "no email"}",
      kind: "person",
      layer: "governance",
      status: "neutral",
      href: "/ownership/people/#{person.id}",
      meta: %{role: role_label, email: person.email, phone: person.phone}
    }

    {node, edge(node_id, "project:#{project_id}", role_label, "governance", "dashed")}
  end

  # ── Domains Layer ───────────────────────────────────────────────────────────

  defp build_domains_layer(app, app_domains, down_ids, monitored_ids) do
    ingress_targets = ingress_infra_ids(app)

    Enum.reduce(app_domains, {[], []}, fn ad, {nodes_acc, edges_acc} ->
      domain = ad.domain
      is_down? = Map.has_key?(down_ids, domain.id)
      is_monitored? = Map.has_key?(monitored_ids, domain.id)

      status =
        cond do
          is_down? -> "critical"
          not is_monitored? -> "warning"
          true -> "healthy"
        end

      node_id = "domain:#{domain.id}"

      node = %{
        id: node_id,
        label: domain.name,
        subtitle: "#{ad.mount_path} · #{ad.role}",
        kind: "domain",
        layer: "domains",
        status: status,
        href: "/domains/#{domain.id}",
        meta: %{
          mount_path: ad.mount_path,
          role: ad.role,
          downtime_active?: is_down?,
          uptime_monitored?: is_monitored?
        }
      }

      new_edges =
        if ingress_targets != [] do
          Enum.map(ingress_targets, &edge(node_id, &1, ad.mount_path, "domains", "solid"))
        else
          [edge(node_id, "app:#{app.id}", ad.mount_path, "domains", "solid")]
        end

      {[node | nodes_acc], new_edges ++ edges_acc}
    end)
  end

  # ── Repositories Layer ──────────────────────────────────────────────────────

  defp build_repositories_layer(app, app_repos, cve_counts, secret_counts) do
    Enum.reduce(app_repos, {[], []}, fn repo, {nodes_acc, edges_acc} ->
      cves = Map.get(cve_counts, repo.id, 0)
      secrets = Map.get(secret_counts, repo.id, 0)

      status =
        cond do
          secrets > 0 -> "critical"
          cves > 0 -> "warning"
          true -> "healthy"
        end

      node_id = "repo:#{repo.id}"

      node = %{
        id: node_id,
        label: repo.external_id || repo.url,
        subtitle: "#{repo.provider} · #{repo.kind || "repo"}",
        kind: "repository",
        layer: "repositories",
        status: status,
        href: "/admin/repositories",
        meta: %{
          url: repo.url,
          provider: repo.provider,
          kind: repo.kind,
          critical_cves: cves,
          active_secrets: secrets
        }
      }

      new_edge = edge(node_id, "app:#{app.id}", "source", "repositories", "dashed")
      {[node | nodes_acc], [new_edge | edges_acc]}
    end)
  end

  # ── Infrastructure Layer (NetworkAccess, InfraNodes, Hosting, Datastores) ───

  defp build_infrastructure_layer(app) do
    {net_nodes, net_edges} = build_network_access_nodes(app)
    {infra_nodes, infra_edges} = build_infra_component_nodes(app)
    {host_nodes, host_edges} = build_hosting_nodes(app)
    {ds_nodes, ds_edges} = build_datastore_nodes(app)

    {net_nodes ++ infra_nodes ++ host_nodes ++ ds_nodes,
     net_edges ++ infra_edges ++ host_edges ++ ds_edges}
  end

  defp build_network_access_nodes(%Application{network_access: nil}), do: {[], []}

  defp build_network_access_nodes(%Application{id: app_id, network_access: net}) do
    node_id = "net:#{net.id}"

    subtitle =
      if net.vpn_gateway_name,
        do: "#{net.access_level} · #{net.vpn_gateway_name}",
        else: net.access_level

    node = %{
      id: node_id,
      label: net.name,
      subtitle: subtitle,
      kind: "network_access",
      layer: "infrastructure",
      status: "neutral",
      href: nil,
      meta: %{access_level: net.access_level, vpn_gateway_name: net.vpn_gateway_name}
    }

    {[node], [edge(node_id, "app:#{app_id}", "access", "infrastructure", "solid")]}
  end

  defp build_infra_component_nodes(%Application{id: app_id, infrastructure_nodes: infra_list}) do
    Enum.reduce(infra_list || [], {[], []}, fn comp, {nodes_acc, edges_acc} ->
      node_id = "infra:#{comp.id}"
      type_label = InfrastructureNode.node_type_label(comp.node_type)

      node = %{
        id: node_id,
        label: comp.name,
        subtitle: Enum.reject([type_label, comp.provider], &is_nil/1) |> Enum.join(" · "),
        kind: "infrastructure_node",
        layer: "infrastructure",
        status: "neutral",
        href: nil,
        meta: %{
          node_type: comp.node_type,
          role: comp.role,
          provider: comp.provider,
          endpoint: comp.endpoint
        }
      }

      new_edge =
        if comp.role in ["ingress", "security"] do
          edge(node_id, "app:#{app_id}", comp.role, "infrastructure", "solid")
        else
          edge("app:#{app_id}", node_id, comp.role, "infrastructure", "solid")
        end

      {[node | nodes_acc], [new_edge | edges_acc]}
    end)
  end

  defp build_hosting_nodes(%Application{hosting_environment: nil}), do: {[], []}

  defp build_hosting_nodes(%Application{id: app_id, hosting_environment: env}) do
    node_id = "hosting:#{env.id}"

    node = %{
      id: node_id,
      label: env.name,
      subtitle:
        Enum.reject([env.provider, env.region, env.environment_tier], &is_nil/1)
        |> Enum.join(" · "),
      kind: "hosting_environment",
      layer: "infrastructure",
      status: "neutral",
      href: nil,
      meta: %{provider: env.provider, region: env.region, tier: env.environment_tier}
    }

    {[node], [edge("app:#{app_id}", node_id, "hosted on", "infrastructure", "dashed")]}
  end

  defp build_datastore_nodes(%Application{id: app_id, datastores: datastores}) do
    Enum.reduce(datastores || [], {[], []}, fn ds, {nodes_acc, edges_acc} ->
      node_id = "ds:#{ds.id}"

      node = %{
        id: node_id,
        label: ds.name,
        subtitle: "#{ds.store_type} · #{ds.role}",
        kind: "datastore",
        layer: "infrastructure",
        status: "neutral",
        href: nil,
        meta: %{store_type: ds.store_type, role: ds.role}
      }

      {[node | nodes_acc],
       [edge("app:#{app_id}", node_id, ds.role, "infrastructure", "solid") | edges_acc]}
    end)
  end

  # ── Dependencies & External Services Layer ──────────────────────────────────

  defp build_dependencies_layer(app, upstream_deps, downstream_deps) do
    {up_nodes, up_edges} =
      Enum.reduce(upstream_deps, {[], []}, fn dep, {n_acc, e_acc} ->
        target = dep.target_application
        node_id = "dep_app:#{target.id}"

        node = %{
          id: node_id,
          label: target.name,
          subtitle: "#{target.app_type} · #{target.criticality}",
          kind: "dependency_app",
          layer: "dependencies",
          status: "neutral",
          href: "/ownership/applications/#{target.id}",
          meta: %{direction: "upstream", dependency_type: dep.dependency_type}
        }

        {[node | n_acc],
         [edge("app:#{app.id}", node_id, dep.dependency_type, "dependencies", "solid") | e_acc]}
      end)

    {down_nodes, down_edges} =
      Enum.reduce(downstream_deps, {[], []}, fn dep, {n_acc, e_acc} ->
        source = dep.source_application
        node_id = "dep_app:#{source.id}"

        node = %{
          id: node_id,
          label: source.name,
          subtitle: "#{source.app_type} · #{source.criticality}",
          kind: "dependency_app",
          layer: "dependencies",
          status: "neutral",
          href: "/ownership/applications/#{source.id}",
          meta: %{direction: "downstream", dependency_type: dep.dependency_type}
        }

        {[node | n_acc],
         [edge(node_id, "app:#{app.id}", dep.dependency_type, "dependencies", "solid") | e_acc]}
      end)

    {ext_nodes, ext_edges} =
      Enum.reduce(app.external_services || [], {[], []}, fn svc, {n_acc, e_acc} ->
        node_id = "ext:#{svc.id}"

        node = %{
          id: node_id,
          label: svc.name,
          subtitle: "#{svc.service_type} · External SaaS",
          kind: "external_service",
          layer: "dependencies",
          status: "neutral",
          href: nil,
          meta: %{service_type: svc.service_type, vendor_url: svc.vendor_url}
        }

        {[node | n_acc],
         [edge("app:#{app.id}", node_id, "integrates", "dependencies", "dashed") | e_acc]}
      end)

    {up_nodes ++ down_nodes ++ ext_nodes, up_edges ++ down_edges ++ ext_edges}
  end

  # ── Readiness Gaps ──────────────────────────────────────────────────────────

  defp compute_readiness_gaps(
         app,
         app_domains,
         app_repos,
         down_ids,
         monitored_ids,
         cve_counts,
         secret_counts
       ) do
    critical? = app.criticality in ["mission_critical", "tier_1"]
    default_sev = if critical?, do: "critical", else: "warning"

    []
    |> maybe_add_gap(
      app.documentation_status == "undocumented" and (app.documentation_links || []) == [],
      %{
        code: "missing_documentation",
        severity: default_sev,
        message: "Application has no runbook or architecture documentation linked."
      }
    )
    |> maybe_add_gap(
      app_repos == [],
      %{
        code: "missing_repositories",
        severity: default_sev,
        message: "No source repositories linked to this application."
      }
    )
    |> maybe_add_gap(
      is_nil(app.technical_owner_id),
      %{
        code: "missing_technical_owner",
        severity: default_sev,
        message: "No Technical Owner / Maintainer assigned to this application."
      }
    )
    |> maybe_add_gap(
      is_nil(app.project) or
        (is_nil(app.project.project_manager) and is_nil(app.project.product_owner)),
      %{
        code: "missing_owners",
        severity: default_sev,
        message: "No Project Manager (PM) or Product Owner (PO) assigned."
      }
    )
    |> maybe_add_gap(
      Enum.any?(app_domains, &(not Map.has_key?(monitored_ids, &1.domain_id))),
      %{
        code: "unmonitored_domains",
        severity: "warning",
        message: "One or more mounted domains have no uptime heartbeat monitoring enabled."
      }
    )
    |> maybe_add_gap(
      map_size(down_ids) > 0,
      %{
        code: "active_downtime",
        severity: "critical",
        message: "Active downtime detected on #{map_size(down_ids)} mounted domain(s)."
      }
    )
    |> maybe_add_gap(
      Enum.sum(Map.values(secret_counts)) > 0,
      %{
        code: "active_secrets",
        severity: "critical",
        message: "Active leaked secrets detected in linked repositories."
      }
    )
    |> maybe_add_gap(
      Enum.sum(Map.values(cve_counts)) > 0,
      %{
        code: "critical_cves",
        severity: "warning",
        message:
          "#{Enum.sum(Map.values(cve_counts))} critical CVE(s) present in linked repositories."
      }
    )
    |> Enum.reverse()
  end

  defp maybe_add_gap(gaps, true, gap), do: [gap | gaps]
  defp maybe_add_gap(gaps, false, _gap), do: gaps

  # ── Live Telemetry Queries (Pure Ecto, Batch — Zero N+1) ────────────────────

  defp active_downtime_domain_ids([]), do: %{}

  defp active_downtime_domain_ids(domain_ids) do
    DowntimeWindow
    |> where([w], w.domain_id in ^domain_ids and is_nil(w.ended_at))
    |> select([w], w.domain_id)
    |> Repo.all()
    |> Map.new(&{&1, true})
  end

  defp monitored_domain_ids([]), do: %{}

  defp monitored_domain_ids(domain_ids) do
    DomainMetadata
    |> where([m], m.domain_id in ^domain_ids and not is_nil(m.heartbeat_interval_minutes))
    |> select([m], m.domain_id)
    |> Repo.all()
    |> Map.new(&{&1, true})
  end

  defp critical_cve_counts_by_repo([]), do: %{}

  defp critical_cve_counts_by_repo(repo_ids) do
    ProjectRepositoryVulnerability
    |> where([v], v.project_repository_id in ^repo_ids and v.severity == "critical")
    |> group_by([v], v.project_repository_id)
    |> select([v], {v.project_repository_id, count(v.id)})
    |> Repo.all()
    |> Map.new()
  end

  defp active_secret_counts_by_repo([]), do: %{}

  defp active_secret_counts_by_repo(repo_ids) do
    ProjectRepositorySecret
    |> where([s], s.project_repository_id in ^repo_ids and s.status == "active")
    |> group_by([s], s.project_repository_id)
    |> select([s], {s.project_repository_id, count(s.id)})
    |> Repo.all()
    |> Map.new()
  end

  defp ingress_infra_ids(%Application{infrastructure_nodes: nodes}) do
    (nodes || [])
    |> Enum.filter(&(&1.role in ["ingress", "security"]))
    |> Enum.map(&"infra:#{&1.id}")
  end

  defp edge(source, target, label, layer, style) do
    %{
      id: "e:#{source}->#{target}:#{label}",
      source: source,
      target: target,
      label: label,
      layer: layer,
      style: style
    }
  end

  defp person_name(nil), do: nil

  defp person_name(person) do
    [person.first_name, person.last_name]
    |> Enum.reject(&(is_nil(&1) or &1 == ""))
    |> Enum.join(" ")
    |> case do
      "" -> person.email || "Person ##{person.id}"
      name -> name
    end
  end
end
