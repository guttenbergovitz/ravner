defmodule Ravner.Inventory.ApplicationRepositoryTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Domains
  alias Ravner.Inventory

  setup do
    admin = user_fixture(%{role: :admin})
    viewer = user_fixture(%{role: :viewer})

    {:ok, brand} =
      Inventory.create_brand(%{name: "Retail Group", slug: "retail-group"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "Retail EU", slug: "retail-eu", brand_id: brand.id},
        actor: admin
      )

    {:ok, project_a} =
      Inventory.create_project(
        %{name: "Brand A", slug: "brand-a", organization_id: org.id},
        actor: admin
      )

    {:ok, project_b} =
      Inventory.create_project(
        %{name: "Brand B", slug: "brand-b", organization_id: org.id},
        actor: admin
      )

    {:ok, app_a} =
      Inventory.create_application(
        %{
          name: "Storelocator A",
          slug: "storelocator-a",
          app_type: :web,
          project_id: project_a.id
        },
        actor: admin
      )

    {:ok, app_b} =
      Inventory.create_application(
        %{
          name: "Storelocator B",
          slug: "storelocator-b",
          app_type: :web,
          project_id: project_b.id
        },
        actor: admin
      )

    {:ok, shared_repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/storelocator",
          kind: "app",
          provider: "github",
          project_id: project_a.id
        },
        actor: admin
      )

    %{
      admin: admin,
      viewer: viewer,
      project_a: project_a,
      project_b: project_b,
      app_a: app_a,
      app_b: app_b,
      shared_repo: shared_repo
    }
  end

  describe "M:N Application <-> ProjectRepository linking" do
    test "links one shared repository to multiple Applications across projects", %{
      admin: admin,
      app_a: app_a,
      app_b: app_b,
      shared_repo: shared_repo
    } do
      assert {:ok, _} =
               Inventory.link_application_repository(app_a.id, shared_repo.id,
                 actor: admin,
                 role: "primary"
               )

      assert {:ok, _} =
               Inventory.link_application_repository(app_b.id, shared_repo.id,
                 actor: admin,
                 role: "frontend"
               )

      assert Enum.map(Inventory.list_application_repositories(app_a.id), & &1.id) == [
               shared_repo.id
             ]

      assert Enum.map(Inventory.list_application_repositories(app_b.id), & &1.id) == [
               shared_repo.id
             ]

      # Unlinking from app_a preserves the repository and app_b link
      assert :ok = Inventory.unlink_application_repository(app_a.id, shared_repo.id, actor: admin)
      assert Inventory.list_application_repositories(app_a.id) == []

      assert Enum.map(Inventory.list_application_repositories(app_b.id), & &1.id) == [
               shared_repo.id
             ]
    end

    test "enforces Ash policies on link and unlink", %{
      admin: admin,
      viewer: viewer,
      app_a: app_a,
      shared_repo: shared_repo
    } do
      assert {:error, :forbidden} =
               Inventory.link_application_repository(app_a.id, shared_repo.id, actor: viewer)

      assert {:ok, _} =
               Inventory.link_application_repository(app_a.id, shared_repo.id, actor: admin)

      assert {:error, :forbidden} =
               Inventory.unlink_application_repository(app_a.id, shared_repo.id, actor: viewer)
    end
  end

  describe "resolve_repositories_for_domain_with_source/1" do
    test "resolves application -> domain -> project fallback with deduplication", %{
      admin: admin,
      project_a: project_a,
      app_a: app_a,
      shared_repo: shared_repo
    } do
      {:ok, domain_pl} =
        Domains.create_domain(
          %{name: "locator.branda.pl", project_id: project_a.id, application_id: app_a.id},
          actor: admin
        )

      {:ok, domain_de} =
        Domains.create_domain(
          %{name: "locator.branda.de", project_id: project_a.id, application_id: app_a.id},
          actor: admin
        )

      {:ok, direct_repo} =
        Inventory.create_project_repository(
          %{
            url: "https://github.com/acme/branda-pl-landing",
            kind: "landing",
            provider: "github",
            project_id: project_a.id,
            domain_id: domain_pl.id
          },
          actor: admin
        )

      {:ok, project_fallback_repo} =
        Inventory.create_project_repository(
          %{
            url: "https://github.com/acme/branda-infra",
            kind: "config",
            provider: "github",
            project_id: project_a.id
          },
          actor: admin
        )

      {:ok, _} =
        Inventory.link_application_repository(app_a.id, shared_repo.id, actor: admin)

      # Both domains inherit the shared Application repository
      resolved_pl = Inventory.resolve_repositories_for_domain_with_source(domain_pl)

      assert Enum.map(resolved_pl, &{&1.repository.id, &1.source}) == [
               {shared_repo.id, :application},
               {direct_repo.id, :domain},
               {project_fallback_repo.id, :project}
             ]

      resolved_de = Inventory.resolve_repositories_for_domain_with_source(domain_de)

      assert Enum.map(resolved_de, &{&1.repository.id, &1.source}) == [
               {shared_repo.id, :application},
               {project_fallback_repo.id, :project}
             ]

      # Deduplication: if direct_repo is also linked to app_a, :application wins and repo appears once
      {:ok, _} =
        Inventory.link_application_repository(app_a.id, direct_repo.id, actor: admin)

      deduped_pl = Inventory.resolve_repositories_for_domain_with_source(domain_pl)

      assert Enum.map(deduped_pl, &{&1.repository.id, &1.source}) == [
               {shared_repo.id, :application},
               {direct_repo.id, :application},
               {project_fallback_repo.id, :project}
             ]
    end

    test "excludes repositories linked to another application from project fallback", %{
      admin: admin,
      project_a: project_a,
      app_a: app_a,
      shared_repo: shared_repo
    } do
      {:ok, _} = Inventory.link_application_repository(app_a.id, shared_repo.id, actor: admin)

      {:ok, standalone_domain} =
        Domains.create_domain(
          %{name: "standalone.branda.pl", project_id: project_a.id},
          actor: admin
        )

      # shared_repo belongs to app_a, so a domain in project_a NOT on app_a should not inherit it
      assert Inventory.resolve_repositories_for_domain(standalone_domain) == []
    end
  end

  describe "RiskScore & affected domain resolution across shared repositories" do
    test "list_affected_domain_ids_for_repository/1 and RiskScore evaluate shared Application repos",
         %{
           admin: admin,
           project_a: project_a,
           project_b: project_b,
           app_a: app_a,
           app_b: app_b,
           shared_repo: shared_repo
         } do
      {:ok, domain_a} =
        Domains.create_domain(
          %{name: "risk-a.example.com", project_id: project_a.id, application_id: app_a.id},
          actor: admin
        )

      {:ok, domain_b} =
        Domains.create_domain(
          %{name: "risk-b.example.com", project_id: project_b.id, application_id: app_b.id},
          actor: admin
        )

      {:ok, _} = Inventory.link_application_repository(app_a.id, shared_repo.id, actor: admin)
      {:ok, _} = Inventory.link_application_repository(app_b.id, shared_repo.id, actor: admin)

      affected =
        shared_repo
        |> Inventory.list_affected_domain_ids_for_repository()
        |> Enum.sort()

      assert affected == Enum.sort([domain_a.id, domain_b.id])

      # Simulate 1 critical CVE on the shared repo
      {:ok, _} =
        Inventory.update_project_repository(
          shared_repo,
          %{vulnerability_count: 1, critical_vuln_count: 1},
          actor: admin
        )

      assert {:ok, risk_a} = Ravner.Governance.RiskScore.recalculate_for_domain(domain_a.id)
      assert {:ok, risk_b} = Ravner.Governance.RiskScore.recalculate_for_domain(domain_b.id)
      assert risk_a.deductions.vulnerabilities > 0
      assert risk_b.deductions.vulnerabilities > 0

      # Project B (which only references shared_repo via app_b) sees it in list_project_repositories/1 (used by SBOM)
      assert shared_repo.id in Enum.map(
               Inventory.list_project_repositories(project_b.id),
               & &1.id
             )
    end
  end
end
