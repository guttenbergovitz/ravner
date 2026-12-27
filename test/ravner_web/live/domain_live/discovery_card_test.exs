defmodule RavnerWeb.DomainLive.DiscoveryCardTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Ravner.AccountsFixtures

  alias Ravner.{Domains, Inventory}

  setup %{conn: conn} do
    admin = user_fixture(%{role: :admin})
    {:ok, domain} = Domains.create_domain(%{name: "what-runs.example.com"}, actor: admin)
    %{conn: conn, admin: admin, domain: domain}
  end

  test "an answer creates the application, shows it on the default tab and on its own page",
       %{conn: conn, admin: admin, domain: domain} do
    {:ok, view, html} = live(log_in_user(conn, admin), ~p"/domains/#{domain.id}")
    assert html =~ "Nobody has named an application here yet."

    view |> element("#discovery-open") |> render_click()

    view
    |> form("#discovery-form",
      discovery: %{
        application_name: "Partner portal",
        body: "Built by an agency in 2019",
        source: "Marek"
      }
    )
    |> render_submit()

    html = render(view)
    refute has_element?(view, "#discovery-form")
    assert has_element?(view, "#discovery-applications", "Partner portal")
    assert has_element?(view, "#discovery-applications", "type not known")
    assert has_element?(view, "#discovery-applications", "Assumed")
    assert html =~ "Built by an agency in 2019"
    refute html =~ "Nobody has named an application here yet."

    [%{id: note_id, application_id: app_id}] =
      Inventory.list_discovery_notes_for_domain(domain.id)

    view |> element("#discovery-confirm-#{note_id}") |> render_click()
    assert has_element?(view, "#discovery-applications", "Confirmed")

    {:ok, app_view, _} = live(log_in_user(conn, admin), ~p"/ownership/applications/#{app_id}")
    assert has_element?(app_view, "#app-discovery-notes", "Built by an agency in 2019")
    app_view |> element("#app-tab-repositories") |> render_click()
    assert_patch(app_view, ~p"/ownership/applications/#{app_id}?tab=repositories")

    view |> element("#discovery-delete-#{note_id}") |> render_click()
    assert has_element?(view, "#discovery-applications", "No source recorded")
  end

  test "a refused answer keeps what was typed", %{conn: conn, admin: admin, domain: domain} do
    {:ok, _} = Inventory.create_application(%{name: "Portal", slug: "portal"}, actor: admin)
    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/domains/#{domain.id}")
    view |> element("#discovery-open") |> render_click()

    view
    |> form("#discovery-form", discovery: %{application_name: "Portal", body: "Long story"})
    |> render_submit()

    assert has_element?(view, "#discovery-error", "already exists")
    assert has_element?(view, "#discovery-body", "Long story")
  end

  test "a viewer reads the notes but cannot add, confirm or remove",
       %{conn: conn, admin: admin, domain: domain} do
    {:ok, note} = Inventory.record_discovery(domain, %{"body" => "Ask Kasia"}, actor: admin)
    viewer = user_fixture(%{role: :viewer})
    {:ok, view, html} = live(log_in_user(conn, viewer), ~p"/domains/#{domain.id}")

    assert html =~ "Ask Kasia"
    refute has_element?(view, "#discovery-open")
    refute has_element?(view, "#discovery-confirm-#{note.id}")
    refute has_element?(view, "#discovery-delete-#{note.id}")
  end

  test "quick edit keeps values it used to replace", %{conn: conn, admin: admin} do
    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Kept",
          slug: "kept",
          criticality: "tier_2",
          code_custody: "hybrid",
          documentation_status: "outdated",
          lifecycle_state: "planned"
        },
        actor: admin
      )

    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/ownership/applications/#{app.id}")
    view |> element("#btn-edit-app-metadata") |> render_click()

    for {field, value} <- [
          criticality: "tier_2",
          code_custody: "hybrid",
          documentation_status: "outdated",
          lifecycle_state: "planned"
        ] do
      assert has_element?(
               view,
               ~s(select[name="application[#{field}]"] option[value="#{value}"][selected])
             )
    end
  end

  test "a contractor named on the domain is shown there, on the application and on its own page",
       %{conn: conn, admin: admin, domain: domain} do
    conn = log_in_user(conn, admin)
    {:ok, view, _} = live(conn, ~p"/domains/#{domain.id}")
    assert has_element?(view, "#discovery-owner", "not known yet")
    view |> element("#discovery-open") |> render_click()

    view
    |> form("#discovery-form",
      discovery: %{application_name: "Partner portal", maintainer: "Agency X"}
    )
    |> render_submit()

    assert has_element?(view, "#discovery-applications", "Agency X")

    [app] = Inventory.list_applications()
    {:ok, app_view, _} = live(conn, ~p"/ownership/applications/#{app.id}")
    assert has_element?(app_view, "#app-maintainer-company", "Agency X")
    assert has_element?(app_view, "#app-owner-company", "Not known yet")

    {:ok, org_view, _} =
      live(conn, ~p"/ownership/organizations/#{app.maintainer_organization_id}?tab=maintains")

    assert has_element?(org_view, "#org-maintained-applications", "Partner portal")
  end

  test "a related domain offers its application, which can then be denied",
       %{conn: conn, admin: admin, domain: domain} do
    {:ok, twin} = Domains.create_domain(%{name: "www.what-runs.example.com"}, actor: admin)

    {:ok, %{application_id: app_id}} =
      Inventory.record_discovery(twin, %{"application_name" => "Portal"}, actor: admin)

    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/domains/#{domain.id}")
    assert has_element?(view, "#discovery-related", "www address")

    view |> element("#discovery-clue-#{twin.id}-#{app_id}") |> render_click()
    assert has_element?(view, "#discovery-applications", "Portal")
    refute has_element?(view, "#discovery-related")

    [%{id: note_id}] = Inventory.list_discovery_notes_for_domain(domain.id)
    view |> element("#discovery-deny-#{note_id}") |> render_click()
    assert has_element?(view, "#discovery-applications", "Denied")
    refute has_element?(view, "#discovery-deny-#{note_id}")
  end

  test "a link for the source is shown once, replaces the old one and can be withdrawn",
       %{conn: conn, admin: admin, domain: domain} do
    {:ok, note} =
      Inventory.record_discovery(domain, %{"body" => "Agency hosts it"}, actor: admin)

    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/domains/#{domain.id}")

    path = fn ->
      view |> element("#discovery-link-#{note.id}") |> render_click()
      [_, path] = Regex.run(~r{value="https?://[^/"]+(/answer/[^"]+)"}, render(view))
      path
    end

    first = path.()
    assert has_element?(view, "#discovery-new-link", "It asks about: Agency hosts it")
    second = path.()
    assert build_conn() |> get(first) |> html_response(404)
    assert build_conn() |> get(second) |> html_response(200) =~ "Agency hosts it"

    {:ok, reopened, _} = live(log_in_user(conn, admin), ~p"/domains/#{domain.id}")
    refute has_element?(reopened, "#discovery-new-link")

    view |> element("#discovery-revoke-#{note.id}") |> render_click()
    refute has_element?(view, "#discovery-new-link")
    assert build_conn() |> get(second) |> html_response(404)
  end
end
