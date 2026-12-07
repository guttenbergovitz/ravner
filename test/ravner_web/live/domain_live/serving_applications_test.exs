defmodule RavnerWeb.DomainLive.ServingApplicationsTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ravner.AccountsFixtures

  alias Ravner.Domains
  alias Ravner.Inventory

  setup %{conn: conn} do
    admin = user_fixture(%{role: :admin})

    {:ok, brand} = Inventory.create_brand(%{name: "GPF Brand", slug: "gpf-brand"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "GPF Org", slug: "gpf-org", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Green Petfood", slug: "green-petfood", organization_id: org.id},
        actor: admin
      )

    {:ok, domain} =
      Domains.create_domain(
        %{name: "greenpetfood.example.com", lifecycle_state: :active, project_id: project.id},
        actor: admin
      )

    {:ok, frontend} =
      Inventory.create_application(
        %{
          name: "GPF Frontend",
          slug: "gpf-frontend",
          app_type: :web,
          project_id: project.id,
          code_custody: "agency",
          documentation_status: "documented"
        },
        actor: admin
      )

    {:ok, pim_plug} =
      Inventory.create_application(
        %{name: "pim-plug", slug: "pim-plug-dom", app_type: :api, project_id: project.id},
        actor: admin
      )

    {:ok, _} =
      Inventory.create_application_documentation_link(
        %{
          application_id: frontend.id,
          title: "GPF Confluence Space",
          url: "https://acme.atlassian.net/wiki/spaces/GPF",
          kind: "confluence"
        },
        actor: admin
      )

    {:ok, _} =
      Inventory.link_application_dependency(frontend.id, pim_plug.id,
        dependency_type: "etl_datasource",
        actor: admin
      )

    %{
      conn: log_in_user(conn, admin),
      domain: domain,
      frontend: frontend,
      pim_plug: pim_plug
    }
  end

  test "attaches and detaches serving applications with Confluence links and upstream deps from DomainShow",
       %{conn: conn, domain: domain, frontend: frontend} do
    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}?tab=governance")

    assert has_element?(view, "#domain-serving-applications-card")

    view |> element("#btn-open-attach-domain-app") |> render_click()
    assert has_element?(view, "#modal-attach-domain-app")

    view
    |> form("#form-attach-domain-app", %{
      "application_id" => to_string(frontend.id),
      "mount_path" => "/",
      "role" => "primary"
    })
    |> render_submit()

    html = render(view)
    assert html =~ "GPF Frontend"
    assert html =~ "Code: agency"
    assert html =~ "Docs: documented"
    assert html =~ "GPF Confluence Space"
    assert html =~ "pim-plug"

    view |> element("[id^='btn-detach-domain-app-']") |> render_click()
    refute render(view) =~ "GPF Confluence Space"
  end
end
