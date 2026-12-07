defmodule RavnerWeb.OwnershipLive.ApplicationShowTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  alias Ravner.Inventory

  setup %{conn: conn} do
    admin = Ravner.AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, org} =
      Inventory.create_organization(%{name: "Digital Delivery Org", slug: "digital-delivery-org"},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Core Web Project", slug: "core-web-project", organization_id: org.id},
        actor: admin
      )

    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Main Commerce Portal",
          slug: "main-commerce-portal",
          app_type: "storefront",
          criticality: "mission_critical",
          project_id: project.id,
          description: "Production customer-facing storefront"
        },
        actor: admin
      )

    authed_conn = log_in_user(conn, admin)
    %{conn: authed_conn, admin: admin, project: project, app: app}
  end

  test "renders application details, overview metrics, and tabs", %{conn: conn, app: app} do
    {:ok, _view, html} = live(conn, ~p"/ownership/applications/#{app.id}")

    assert html =~ "Main Commerce Portal"
    assert html =~ "storefront"
    assert html =~ "mission_critical"
    assert html =~ "Overview"
    assert html =~ "Topology Map"
    assert html =~ "Domains"
    assert html =~ "Datastores"
    assert html =~ "Dependencies &amp; Integrations"
    assert html =~ "Policy Constraints"
    assert html =~ "Audit Trail"
  end

  test "updates application metadata via modal form", %{conn: conn, app: app} do
    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}")

    view
    |> element("#btn-edit-app-metadata")
    |> render_click()

    assert has_element?(view, "#modal-edit-app-metadata")

    view
    |> form("#form-edit-app", %{
      "application" => %{
        "name" => "Main Commerce Portal Enterprise",
        "description" => "Updated enterprise commerce description"
      }
    })
    |> render_submit()

    refreshed_html = render(view)
    assert refreshed_html =~ "Main Commerce Portal Enterprise"
    assert refreshed_html =~ "Updated enterprise commerce description"
  end

  test "provisions and deletes a datastore", %{conn: conn, app: app} do
    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=datastores")

    view
    |> element("#btn-open-add-datastore")
    |> render_click()

    assert has_element?(view, "#modal-add-datastore")

    view
    |> form("#form-add-datastore", %{
      "datastore" => %{
        "name" => "Commerce PostgreSQL",
        "store_type" => "postgresql",
        "role" => "primary_database",
        "notes" => "PostgreSQL 16 cluster"
      }
    })
    |> render_submit()

    html = render(view)
    assert html =~ "Commerce PostgreSQL"
    assert html =~ "primary_database"

    # Delete datastore
    view
    |> element("button[title='Remove datastore']")
    |> render_click()

    refute render(view) =~ "Commerce PostgreSQL"
  end

  test "registers and removes architecture policy constraints", %{conn: conn, app: app} do
    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=constraints")

    view
    |> element("#btn-open-add-constraint")
    |> render_click()

    assert has_element?(view, "#modal-add-constraint")

    view
    |> form("#form-add-constraint", %{
      "architecture_constraint" => %{
        "name" => "EAA WCAG 2.1 AA Mandate",
        "category" => "accessibility",
        "rule_type" => "mandatory_compliance",
        "enforcement_level" => "blocking",
        "compliance_status" => "compliant"
      }
    })
    |> render_submit()

    html = render(view)
    assert html =~ "EAA WCAG 2.1 AA Mandate"
    assert html =~ "accessibility"
    assert html =~ "compliant"

    # Delete constraint
    view
    |> element("button[title='Delete constraint']")
    |> render_click()

    refute render(view) =~ "EAA WCAG 2.1 AA Mandate"
  end

  test "audit tab streams the paper trail and shows the revision count", %{
    conn: conn,
    admin: admin,
    app: app
  } do
    assert {:ok, _updated} =
             Inventory.update_application(app, %{"name" => "Renamed Commerce Portal"},
               actor: admin
             )

    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=audit")

    assert has_element?(view, "#application-audit-versions")

    rows = view |> element("#application-audit-versions") |> render()
    revisions = length(Inventory.list_application_versions(app.id))

    assert revisions > 0
    assert length(String.split(rows, "Revision #")) - 1 == revisions
    assert rows =~ "changed: name"
    assert rows =~ "actor: #{admin.email}"
    assert render(view) =~ "#{revisions} revisions"

    [latest | _rest] = Inventory.list_application_versions(app.id)
    assert latest.actor_id == admin.id
  end

  test "audit tab labels versions written without a user as system", %{conn: conn, app: app} do
    assert {:ok, _updated} =
             Inventory.update_application(app, %{"name" => "Renamed by Automation"},
               actor: Ravner.Governance.AshRunner.system_actor()
             )

    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=audit")

    assert view |> element("#application-audit-versions") |> render() =~ "actor: System"
  end

  test "picker modals open and close from their tab actions", %{conn: conn, app: app} do
    pickers = [
      {"domains", "#btn-open-attach-domain", "#modal-attach-domain", "close_add_domain"},
      {"services", "#btn-open-link-service", "#modal-link-service", "close_link_service"},
      {"repositories", "#btn-link-app-repository", "#modal-link-repository",
       "close_link_repository"},
      {"architecture", "#btn-open-link-value-stream", "#modal-link-value-stream",
       "close_link_value_stream"},
      {"architecture", "#btn-open-link-capability", "#modal-link-capability",
       "close_link_capability"}
    ]

    for {tab, button, modal, close_event} <- pickers do
      {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=#{tab}")

      view |> element(button) |> render_click()
      assert has_element?(view, modal)
      assert has_element?(view, modal <> "-title")

      render_hook(view, close_event, %{})
      refute has_element?(view, modal)
    end
  end

  test "links and unlinks a repository via M:N application_repositories", %{
    conn: conn,
    admin: admin,
    app: app
  } do
    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/commerce-storefront",
          external_id: "acme/commerce-storefront",
          kind: "app",
          provider: "github",
          project_id: app.project_id
        },
        actor: admin
      )

    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=repositories")

    view |> element("#btn-link-app-repository") |> render_click()
    assert has_element?(view, "#modal-link-repository")

    view |> element("#btn-modal-link-repo-#{repo.id}") |> render_click()
    assert has_element?(view, "#app-repo-#{repo.id}")
    assert render(view) =~ "acme/commerce-storefront"

    view |> element("#btn-unlink-app-repo-#{repo.id}") |> render_click()
    refute has_element?(view, "#app-repo-#{repo.id}")
  end

  test "links and removes an upstream application dependency", %{
    conn: conn,
    admin: admin,
    app: app
  } do
    {:ok, pim_plug} =
      Inventory.create_application(
        %{name: "pim-plug ETL", slug: "pim-plug-ui", app_type: :api, project_id: app.project_id},
        actor: admin
      )

    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=services")

    view |> element("#btn-open-link-dependency") |> render_click()
    assert has_element?(view, "#modal-link-dependency")

    view
    |> form("#form-link-dependency", %{
      "target_application_id" => to_string(pim_plug.id),
      "dependency_type" => "etl_datasource",
      "notes" => "PIM catalog feed"
    })
    |> render_submit()

    html = render(view)
    assert html =~ "pim-plug ETL"
    assert html =~ "etl_datasource"
    assert html =~ "PIM catalog feed"

    # Downstream blast radius is immediately visible on pim-plug's page
    {:ok, pim_view, pim_html} =
      live(conn, ~p"/ownership/applications/#{pim_plug.id}?tab=services")

    assert pim_html =~ app.name
    assert has_element?(pim_view, "#app-downstream-deps")
  end

  test "updates code custody / documentation status and manages Confluence links", %{
    conn: conn,
    app: app
  } do
    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}")

    view |> element("#btn-edit-app-metadata") |> render_click()

    view
    |> form("#form-edit-app", %{
      "application" => %{
        "code_custody" => "agency",
        "custody_notes" => "Maintained by Agency Partner",
        "documentation_status" => "documented"
      }
    })
    |> render_submit()

    html = render(view)
    assert html =~ "Code: agency"
    assert html =~ "Docs: documented"
    assert html =~ "Maintained by Agency Partner"

    view |> element("#btn-open-add-doc-link") |> render_click()
    assert has_element?(view, "#modal-add-doc-link")

    view
    |> form("#form-add-doc-link", %{
      "title" => "Green Petfood Frontend — Confluence",
      "url" => "https://acme.atlassian.net/wiki/spaces/GPF",
      "kind" => "confluence"
    })
    |> render_submit()

    assert render(view) =~ "Green Petfood Frontend — Confluence"
    assert has_element?(view, "#app-documentation-links-list")

    {:ok, repo_view, repo_html} =
      live(conn, ~p"/ownership/applications/#{app.id}?tab=repositories")

    assert repo_html =~ "Source code is maintained externally (agency)"
    assert has_element?(repo_view, "#app-custody-badge")
  end
end
