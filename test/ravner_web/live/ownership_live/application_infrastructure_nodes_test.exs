defmodule RavnerWeb.OwnershipLive.ApplicationInfrastructureNodesTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Inventory

  test "admin can add and remove infrastructure nodes on ApplicationShow", %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Checkout API",
          slug: "checkout-api-#{System.unique_integer([:positive])}",
          app_type: "api",
          criticality: "mission_critical"
        },
        actor: admin
      )

    conn = log_in_user(conn, admin)
    {:ok, view, _html} = live(conn, ~p"/ownership/applications/#{app.id}?tab=datastores")

    assert has_element?(view, "#btn-open-add-infrastructure-node")
    view |> element("#btn-open-add-infrastructure-node") |> render_click()
    assert has_element?(view, "#modal-add-infrastructure-node")

    html =
      view
      |> form("#form-add-infrastructure-node", %{
        "infrastructure_node" => %{
          "name" => "AWS ALB Production",
          "node_type" => "load_balancer",
          "role" => "ingress",
          "provider" => "AWS",
          "endpoint" => "alb-checkout-prod.eu-central-1.elb.amazonaws.com"
        }
      })
      |> render_submit()

    assert html =~ "AWS ALB Production"
    assert html =~ "Load Balancer"

    [node] = Inventory.list_infrastructure_nodes(application_id: app.id)
    assert has_element?(view, "#infra-node-#{node.id}")

    view |> element("#btn-delete-infra-node-#{node.id}") |> render_click()
    refute has_element?(view, "#infra-node-#{node.id}")
    assert Inventory.list_infrastructure_nodes(application_id: app.id) == []
  end
end
