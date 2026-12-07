defmodule Ravner.Architecture.TopologyGraphTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Architecture.{D2Serializer, MermaidSerializer, TopologyGraph}
  alias Ravner.Domains
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.Scans.ProjectRepositoryVulnerability
  alias Ravner.Uptime.DowntimeWindow

  defp build_full_topology do
    admin = user_fixture(%{role: :admin})
    opts = [actor: admin]
    uniq = System.unique_integer([:positive])

    {:ok, pm} =
      Inventory.create_person(
        %{first_name: "Klara", last_name: "PM", email: "pm@topo.test"},
        opts
      )

    {:ok, po} =
      Inventory.create_person(%{first_name: "Jan", last_name: "PO", email: "po@topo.test"}, opts)

    {:ok, brand} =
      Inventory.create_brand(%{name: "Topo Brand #{uniq}", slug: "topo-brand-#{uniq}"}, opts)

    {:ok, org} =
      Inventory.create_organization(
        %{
          name: "Topo Org #{uniq}",
          slug: "topo-org-#{uniq}",
          type: :internal,
          brand_id: brand.id
        },
        opts
      )

    {:ok, project} =
      Inventory.create_project(
        %{
          name: "Topo Project #{uniq}",
          slug: "topo-proj-#{uniq}",
          organization_id: org.id,
          project_manager_id: pm.id,
          product_owner_id: po.id
        },
        opts
      )

    {:ok, env} =
      Inventory.create_hosting_environment(
        %{
          name: "AWS EU #{uniq}",
          slug: "aws-eu-#{uniq}",
          provider: "aws",
          region: "eu-central-1",
          environment_tier: "production"
        },
        opts
      )

    {:ok, net} =
      Inventory.create_network_access(
        %{
          name: "Public + VPN #{uniq}",
          slug: "pub-vpn-#{uniq}",
          access_level: "vpn_only",
          vpn_gateway_name: "wg-prod-01"
        },
        opts
      )

    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Checkout Storefront",
          slug: "checkout-sf-#{uniq}",
          app_type: "storefront",
          criticality: "mission_critical",
          project_id: project.id,
          hosting_environment_id: env.id,
          network_access_id: net.id
        },
        opts
      )

    {:ok, upstream_app} =
      Inventory.create_application(
        %{
          name: "ERP Pricing API",
          slug: "erp-pricing-#{uniq}",
          app_type: "api",
          criticality: "tier_1",
          project_id: project.id
        },
        opts
      )

    {:ok, _dep} =
      Inventory.link_application_dependency(app.id, upstream_app.id,
        dependency_type: "api",
        actor: admin
      )

    {:ok, _lb} =
      Inventory.create_infrastructure_node(
        %{
          name: "Cloudflare WAF",
          slug: "cf-waf-#{uniq}",
          node_type: "waf_cdn",
          role: "security",
          provider: "Cloudflare",
          application_id: app.id
        },
        opts
      )

    {:ok, _ds} =
      Inventory.create_datastore(
        %{
          name: "Orders Postgres",
          slug: "orders-pg-#{uniq}",
          store_type: "postgresql",
          role: "primary_database",
          application_id: app.id
        },
        opts
      )

    {:ok, domain} =
      Domains.create_domain(%{name: "shop-#{uniq}.topo.test", project_id: project.id}, opts)

    {:ok, _ad} =
      Inventory.link_application_domain(app.id, domain.id, mount_path: "/shop", actor: admin)

    # Active downtime on domain
    Repo.insert!(%DowntimeWindow{
      domain_id: domain.id,
      started_at: DateTime.utc_now(:second),
      failure_threshold_used: 2
    })

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          external_id: "acme/checkout-sf-#{uniq}",
          url: "https://github.com/acme/checkout-sf-#{uniq}",
          provider: "github",
          project_id: project.id
        },
        opts
      )

    {:ok, _ar} =
      Inventory.link_application_repository(app.id, repo.id, role: "primary", actor: admin)

    Repo.insert!(%ProjectRepositoryVulnerability{
      project_repository_id: repo.id,
      ecosystem: "npm",
      package_name: "next",
      package_version: "14.0.0",
      cve_id: "CVE-2026-99999",
      osv_id: "GHSA-test-#{uniq}",
      severity: "critical"
    })

    %{app: app, domain: domain}
  end

  describe "TopologyGraph.build_for_application/1" do
    test "builds all 5 layers with ingress routing, live health/CVE overlays, and readiness gaps" do
      %{app: app, domain: domain} = build_full_topology()

      graph = TopologyGraph.build_for_application(app.id)

      assert graph.application.critical? == true
      assert graph.stats.domains_count == 1
      assert graph.stats.repositories_count == 1
      assert graph.stats.infrastructure_count == 2
      assert graph.stats.dependencies_count == 1

      kinds = MapSet.new(graph.nodes, & &1.kind)

      for expected <- [
            "application",
            "brand",
            "organization",
            "project",
            "person",
            "domain",
            "repository",
            "infrastructure_node",
            "hosting_environment",
            "network_access",
            "datastore",
            "dependency_app"
          ] do
        assert MapSet.member?(kinds, expected), "expected node kind #{expected}"
      end

      # Domain routes through security/ingress InfrastructureNode (Cloudflare WAF)
      domain_node = Enum.find(graph.nodes, &(&1.id == "domain:#{domain.id}"))
      assert domain_node.status == "critical"

      assert Enum.any?(
               graph.edges,
               &(&1.source == "domain:#{domain.id}" and String.starts_with?(&1.target, "infra:"))
             )

      # Readiness gaps capture active downtime, missing docs, and critical CVEs
      gap_codes = Enum.map(graph.readiness_gaps, & &1.code)
      assert "active_downtime" in gap_codes
      assert "missing_documentation" in gap_codes
      assert "critical_cves" in gap_codes
    end
  end

  describe "D2Serializer & MermaidSerializer" do
    test "serializes TopologyGraph into valid D2 and Mermaid flowcharts" do
      %{app: app} = build_full_topology()
      graph = TopologyGraph.build_for_application(app.id)

      d2 = D2Serializer.serialize_graph(graph)
      assert d2 =~ "direction: right"
      assert d2 =~ "Checkout Storefront"
      assert d2 =~ "shape: cylinder"
      assert d2 =~ "shape: diamond"
      assert d2 =~ "shape: person"

      mermaid = MermaidSerializer.serialize_graph(graph)
      assert mermaid =~ "flowchart LR"
      assert mermaid =~ "Checkout Storefront"
      assert mermaid =~ "Cloudflare WAF"
      assert mermaid =~ "Orders Postgres"
    end
  end
end
