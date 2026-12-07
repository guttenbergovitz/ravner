defmodule Ravner.Inventory.ApplicationDependencyTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Inventory

  setup do
    admin = user_fixture(%{role: :admin})
    viewer = user_fixture(%{role: :viewer})

    {:ok, brand} = Inventory.create_brand(%{name: "Dep Brand", slug: "dep-brand"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "Dep Org", slug: "dep-org", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Dep Project", slug: "dep-project", organization_id: org.id},
        actor: admin
      )

    {:ok, storefront} =
      Inventory.create_application(
        %{name: "Green Petfood Web", slug: "gpf-web", app_type: :web, project_id: project.id},
        actor: admin
      )

    {:ok, pim_plug} =
      Inventory.create_application(
        %{name: "pim-plug", slug: "pim-plug", app_type: :api, project_id: project.id},
        actor: admin
      )

    %{admin: admin, viewer: viewer, storefront: storefront, pim_plug: pim_plug}
  end

  test "links upstream/downstream dependencies, rejects self-dependency, and enforces RBAC", %{
    admin: admin,
    viewer: viewer,
    storefront: storefront,
    pim_plug: pim_plug
  } do
    assert {:error, :forbidden} =
             Inventory.link_application_dependency(storefront.id, pim_plug.id, actor: viewer)

    assert {:error, _} =
             Inventory.link_application_dependency(storefront.id, storefront.id, actor: admin)

    assert {:ok, dep} =
             Inventory.link_application_dependency(storefront.id, pim_plug.id,
               dependency_type: "etl_datasource",
               notes: "Product catalog sync from PIM",
               actor: admin
             )

    assert [up] = Inventory.list_upstream_dependencies(storefront.id)
    assert up.target_application.name == "pim-plug"
    assert up.dependency_type == "etl_datasource"

    assert [down] = Inventory.list_downstream_dependencies(pim_plug.id)
    assert down.source_application.name == "Green Petfood Web"

    assert {:error, :forbidden} = Inventory.unlink_application_dependency(dep.id, actor: viewer)
    assert :ok = Inventory.unlink_application_dependency(dep.id, actor: admin)
    assert Inventory.list_upstream_dependencies(storefront.id) == []
  end
end
