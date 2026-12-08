defmodule RavnerWeb.OwnershipLive.GovernanceUxTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Inventory

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    editor = AccountsFixtures.user_fixture(%{role: :editor})
    %{conn: log_in_user(conn, admin), admin: admin, editor: editor}
  end

  test "exposes Compliance & Risk links in Governance dropdown for editors and renders shared Ownership tabs",
       %{conn: conn, editor: editor} do
    editor_conn = log_in_user(conn, editor)

    {:ok, view, _html} = live(editor_conn, ~p"/ownership/landscape")
    assert has_element?(view, "#nav-governance-compliance")
    assert has_element?(view, "#nav-governance-risk-exceptions")
    assert has_element?(view, "#nav-governance-renewals")
    assert has_element?(view, "#nav-governance-executive")
    assert has_element?(view, "#ownership-shared-tabs")
  end

  test "supports Digital Landscape governance quick filters and Cards/Table view switcher", %{
    conn: conn,
    admin: admin
  } do
    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Legacy Agency Portal",
          slug: "legacy-agency-portal",
          app_type: "portal",
          criticality: "mission_critical",
          code_custody: "agency",
          documentation_status: "undocumented"
        },
        actor: admin
      )

    {:ok, view, _html} = live(conn, ~p"/ownership/landscape")
    assert has_element?(view, "#landscape-filter-missing-owner")
    assert has_element?(view, "#landscape-filter-agency")
    assert has_element?(view, "#landscape-filter-undocumented")

    view |> element("#landscape-filter-missing-owner") |> render_click()
    assert render(view) =~ app.name

    view |> element("#landscape-view-table") |> render_click()
    assert has_element?(view, "#landscape-apps-table")
    assert render(view) =~ app.name
  end

  test "surfaces Readiness Gaps banner on ApplicationShow Overview and drills down on /admin/compliance",
       %{conn: conn, admin: admin} do
    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Core Payments API",
          slug: "core-payments-api",
          app_type: "api",
          criticality: "mission_critical",
          code_custody: "internal",
          documentation_status: "undocumented"
        },
        actor: admin
      )

    {:ok, app_view, app_html} = live(conn, ~p"/ownership/applications/#{app.id}")
    assert has_element?(app_view, "#app-readiness-attention-banner")
    assert app_html =~ "Missing Technical Owner on critical application"

    {:ok, comp_view, _html} = live(conn, ~p"/admin/compliance")
    assert has_element?(comp_view, "#compliance-details-btn-critical_app_owners")

    comp_view |> element("#compliance-details-btn-critical_app_owners") |> render_click()
    assert has_element?(comp_view, "#compliance-details-critical_app_owners")
    assert render(comp_view) =~ "Core Payments API"
  end

  test "supports Only-with-gaps filter and collapsible onboarding on /ownership", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/ownership")
    assert has_element?(view, "#ownership-onboarding-details")
    assert has_element?(view, "#ownership-gaps-toggle")

    view |> element("#ownership-gaps-toggle") |> render_click()
    assert has_element?(view, "#brand-search-count")
  end
end
