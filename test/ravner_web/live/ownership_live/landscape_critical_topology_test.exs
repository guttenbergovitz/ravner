defmodule RavnerWeb.OwnershipLive.LandscapeCriticalTopologyTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Inventory

  test "Critical Only filter isolates mission_critical and tier_1 apps and links to Topology Map",
       %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    uniq = System.unique_integer([:positive])

    {:ok, critical_app} =
      Inventory.create_application(
        %{
          name: "Core Billing #{uniq}",
          slug: "core-billing-#{uniq}",
          app_type: "api",
          criticality: "mission_critical"
        },
        actor: admin
      )

    {:ok, internal_app} =
      Inventory.create_application(
        %{
          name: "Internal Wiki #{uniq}",
          slug: "internal-wiki-#{uniq}",
          app_type: "portal",
          criticality: "internal"
        },
        actor: admin
      )

    conn = log_in_user(conn, admin)
    {:ok, view, html} = live(conn, ~p"/ownership/landscape")

    assert html =~ critical_app.name
    assert html =~ internal_app.name
    assert has_element?(view, "#landscape-topology-link-#{critical_app.id}")

    filtered_html = view |> element("#landscape-filter-critical") |> render_click()
    assert filtered_html =~ critical_app.name
    refute filtered_html =~ internal_app.name
  end
end
