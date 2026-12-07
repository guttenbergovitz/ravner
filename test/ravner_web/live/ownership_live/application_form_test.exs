defmodule RavnerWeb.OwnershipLive.ApplicationFormTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.{AccountsFixtures, Domains, Inventory}

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin, name: "Admin User"})

    {:ok, brand} = Inventory.create_brand(%{name: "AcmeBrand", slug: "acme-brand"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "AcmeOrg", slug: "acme-org", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Storefront Project", slug: "storefront-project", organization_id: org.id},
        actor: admin
      )

    {:ok, tech_lead} =
      Inventory.create_person(
        %{
          first_name: "Tomasz",
          last_name: "Kowalski",
          email: "tomasz.k@example.com",
          teams_handle: "tomasz.k@corp.example"
        },
        actor: admin
      )

    {:ok, backup} =
      Inventory.create_person(
        %{
          first_name: "Maja",
          last_name: "Nowak",
          email: "maja.n@example.com"
        },
        actor: admin
      )

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/storefront-web",
          kind: "website",
          provider: "github",
          project_id: project.id
        },
        actor: admin
      )

    {:ok, domain} =
      Domains.create_domain(
        %{name: "shop.acme.example", project_id: project.id},
        actor: admin
      )

    %{
      conn: log_in_user(conn, admin),
      admin: admin,
      project: project,
      tech_lead: tech_lead,
      backup: backup,
      repo: repo,
      domain: domain
    }
  end

  test "creates an application with technical contacts, existing repo, inline new repo, and domain",
       %{
         conn: conn,
         project: project,
         tech_lead: tech_lead,
         backup: backup,
         repo: repo,
         domain: domain
       } do
    {:ok, view, _html} = live(conn, ~p"/ownership/applications/new?project_id=#{project.id}")

    assert has_element?(view, "#application-workbench-form")
    assert has_element?(view, "#application-summary-card")

    view |> element("#crit-card-mission_critical") |> render_click()
    view |> element("#pick-repo-#{repo.id}") |> render_click()
    view |> element("#pick-domain-#{domain.id}") |> render_click()

    render_hook(view, "update_inline_repo", %{
      "inline_repo_url" => "https://github.com/acme/storefront-api",
      "inline_repo_kind" => "api"
    })

    view |> element("#btn-queue-new-repo") |> render_click()

    {:ok, show_view, show_html} =
      view
      |> form("#application-workbench-form", %{
        application: %{
          name: "B2C Storefront",
          app_type: "storefront",
          lifecycle_state: "active",
          code_custody: "hybrid",
          custody_notes: "Internal lead + agency dev",
          documentation_status: "partial",
          project_id: project.id,
          technical_owner_id: tech_lead.id,
          backup_contact_id: backup.id,
          description: "Main customer storefront"
        }
      })
      |> render_submit()
      |> follow_redirect(conn)

    assert has_element?(show_view, "#app-technical-contacts")
    assert show_html =~ "Tomasz Kowalski"
    assert show_html =~ "Teams: tomasz.k@corp.example"
    assert show_html =~ "Maja Nowak"

    [app] = Inventory.list_applications(project_id: project.id)
    assert app.name == "B2C Storefront"
    assert app.criticality == "mission_critical"
    assert app.technical_owner_id == tech_lead.id
    assert app.backup_contact_id == backup.id

    linked_repos = Inventory.list_application_repositories(app.id)
    assert length(linked_repos) == 2
    assert Enum.any?(linked_repos, &(&1.url == "https://github.com/acme/storefront-api"))

    linked_domains = Inventory.list_application_domains(app.id)
    assert Enum.map(linked_domains, & &1.domain_id) == [domain.id]
  end

  test "assigns technical owner to repository inline on project repositories tab", %{
    conn: conn,
    project: project,
    repo: repo,
    tech_lead: tech_lead
  } do
    {:ok, view, _html} = live(conn, ~p"/ownership/projects/#{project.id}?tab=repositories")

    assert has_element?(view, "#repo-owner-form-#{repo.id}")

    view
    |> element("#repo-owner-form-#{repo.id}")
    |> render_change(%{
      "repo_id" => to_string(repo.id),
      "technical_owner_id" => to_string(tech_lead.id)
    })

    [updated_repo] = Inventory.list_project_repositories(project.id)
    assert updated_repo.technical_owner_id == tech_lead.id
  end

  test "blocks viewer role from accessing /ownership/applications/new" do
    viewer = AccountsFixtures.user_fixture(%{role: :viewer})
    viewer_conn = log_in_user(build_conn(), viewer)

    assert {:error, {:redirect, %{to: _}}} = live(viewer_conn, ~p"/ownership/applications/new")
  end
end
