defmodule Ravner.Inventory.ApplicationDomainTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Domains
  alias Ravner.Governance.RiskScore
  alias Ravner.Inventory

  setup do
    admin = user_fixture(%{role: :admin})
    viewer = user_fixture(%{role: :viewer})

    {:ok, brand} =
      Inventory.create_brand(%{name: "Hybrid Brand", slug: "hybrid-brand"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "Hybrid Org", slug: "hybrid-org", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Hybrid Store", slug: "hybrid-store", organization_id: org.id},
        actor: admin
      )

    {:ok, payload_app} =
      Inventory.create_application(
        %{name: "Payload CMS", slug: "payload-cms", app_type: :web, project_id: project.id},
        actor: admin
      )

    {:ok, magento_app} =
      Inventory.create_application(
        %{
          name: "Headless Magento",
          slug: "headless-magento",
          app_type: :api,
          project_id: project.id
        },
        actor: admin
      )

    {:ok, locator_app} =
      Inventory.create_application(
        %{
          name: "Storelocator Widget",
          slug: "storelocator-widget",
          app_type: :web,
          project_id: project.id
        },
        actor: admin
      )

    {:ok, domain} =
      Domains.create_domain(
        %{name: "hybrid-brand.example.com", project_id: project.id, lifecycle_state: :active},
        actor: admin
      )

    %{
      admin: admin,
      viewer: viewer,
      project: project,
      payload_app: payload_app,
      magento_app: magento_app,
      locator_app: locator_app,
      domain: domain
    }
  end

  test "mounts multiple applications on one domain and resolves all their repositories + RiskScore",
       %{
         admin: admin,
         project: project,
         payload_app: payload_app,
         magento_app: magento_app,
         locator_app: locator_app,
         domain: domain
       } do
    {:ok, payload_repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/payload-cms",
          kind: "cms",
          provider: "github",
          project_id: project.id
        },
        actor: admin
      )

    {:ok, magento_repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/magento-backend",
          kind: "api",
          provider: "github",
          project_id: project.id,
          vulnerability_count: 2,
          critical_vuln_count: 1
        },
        actor: admin
      )

    {:ok, locator_repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/storelocator",
          kind: "app",
          provider: "github",
          project_id: project.id
        },
        actor: admin
      )

    {:ok, _} =
      Inventory.link_application_repository(payload_app.id, payload_repo.id, actor: admin)

    {:ok, _} =
      Inventory.link_application_repository(magento_app.id, magento_repo.id, actor: admin)

    {:ok, _} =
      Inventory.link_application_repository(locator_app.id, locator_repo.id, actor: admin)

    # Mount all 3 applications on the same domain with distinct paths/roles
    assert {:ok, _} =
             Inventory.link_application_domain(payload_app.id, domain.id,
               mount_path: "/",
               role: "primary",
               actor: admin
             )

    assert {:ok, _} =
             Inventory.link_application_domain(magento_app.id, domain.id,
               mount_path: "/shop",
               role: "path_proxy",
               actor: admin
             )

    assert {:ok, _} =
             Inventory.link_application_domain(locator_app.id, domain.id,
               mount_path: "/locator",
               role: "webcomponent",
               actor: admin
             )

    mounts = Inventory.list_domain_applications(domain.id)

    assert Enum.map(mounts, &{&1.application.name, &1.mount_path, &1.role}) == [
             {"Payload CMS", "/", "primary"},
             {"Storelocator Widget", "/locator", "webcomponent"},
             {"Headless Magento", "/shop", "path_proxy"}
           ]

    # Canonical resolver returns all 3 repositories from all 3 serving applications
    resolved_ids =
      domain
      |> Inventory.resolve_repositories_for_domain()
      |> Enum.map(& &1.id)
      |> Enum.sort()

    assert resolved_ids == Enum.sort([payload_repo.id, magento_repo.id, locator_repo.id])

    # Every repo knows it affects this domain, and RiskScore reflects Magento's critical CVE
    assert domain.id in Inventory.list_affected_domain_ids_for_repository(magento_repo)
    assert domain.id in Inventory.list_affected_domain_ids_for_repository(locator_repo)
    assert {:ok, risk} = RiskScore.recalculate_for_domain(domain.id)
    assert risk.deductions.vulnerabilities > 0

    # Unlinking removes only the requested mount
    assert :ok = Inventory.unlink_application_domain(locator_app.id, domain.id, actor: admin)
    assert length(Inventory.list_domain_applications(domain.id)) == 2
  end

  test "enforces Ash policies on link and unlink", %{
    admin: admin,
    viewer: viewer,
    payload_app: payload_app,
    domain: domain
  } do
    assert {:error, :forbidden} =
             Inventory.link_application_domain(payload_app.id, domain.id, actor: viewer)

    assert {:ok, _} =
             Inventory.link_application_domain(payload_app.id, domain.id, actor: admin)

    assert {:error, :forbidden} =
             Inventory.unlink_application_domain(payload_app.id, domain.id, actor: viewer)
  end
end
