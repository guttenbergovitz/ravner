defmodule RavnerWeb.OwnershipLive.ApplicationTopologyTabTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Inventory

  test "renders interactive Topology Map tab, handles layer toggles, node selection, and D2/Mermaid export",
       %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    uniq = System.unique_integer([:positive])

    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Payments Gateway #{uniq}",
          slug: "payments-gw-#{uniq}",
          app_type: "api",
          criticality: "mission_critical"
        },
        actor: admin
      )

    {:ok, node} =
      Inventory.create_infrastructure_node(
        %{
          name: "AWS ALB Payments",
          slug: "aws-alb-pay-#{uniq}",
          node_type: "load_balancer",
          role: "ingress",
          provider: "AWS",
          application_id: app.id
        },
        actor: admin
      )

    conn = log_in_user(conn, admin)
    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=topology")

    assert has_element?(view, "#application-topology-panel")
    assert has_element?(view, "#topology-graph-canvas[phx-hook='TopologyGraph']")
    assert has_element?(view, "#topology-readiness-panel")

    # Toggle infrastructure layer off and verify push_event
    view |> element("#topology-layer-infrastructure") |> render_click()
    assert_push_event(view, "topology_update", %{direction: "LR"})

    # Switch layout direction to TB
    view |> element("#topology-dir-tb") |> render_click()
    assert_push_event(view, "topology_update", %{direction: "TB"})

    # Select node and verify inspector panel updates
    inspector_html = render_hook(view, "topology_select_node", %{"id" => "infra:#{node.id}"})
    assert inspector_html =~ "AWS ALB Payments"
    assert inspector_html =~ "load_balancer"

    # Export D2 & Mermaid push download events
    view |> element("#topology-export-d2") |> render_click()

    assert_push_event(view, "topology_download_text", %{
      filename: filename_d2,
      content: d2_content
    })

    assert String.ends_with?(filename_d2, "-topology.d2")
    assert d2_content =~ "AWS ALB Payments"

    view |> element("#topology-export-mermaid") |> render_click()

    assert_push_event(view, "topology_download_text", %{
      filename: filename_mmd,
      content: mmd_content
    })

    assert String.ends_with?(filename_mmd, "-topology.mmd")
    assert mmd_content =~ "flowchart LR"
  end
end
