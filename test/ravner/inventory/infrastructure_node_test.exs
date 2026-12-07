defmodule Ravner.Inventory.InfrastructureNodeTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory
  alias Ravner.Inventory.InfrastructureNode

  defp build_app(admin) do
    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Core Shop #{System.unique_integer([:positive])}",
          slug: "core-shop-#{System.unique_integer([:positive])}",
          app_type: "storefront",
          criticality: "mission_critical"
        },
        actor: admin
      )

    app
  end

  describe "InfrastructureNode governance CRUD" do
    test "creates, lists, updates, deletes, and records VersionActor audit history" do
      admin = user_fixture(%{role: :admin})
      viewer = user_fixture(%{role: :viewer})
      app = build_app(admin)

      attrs = %{
        name: "Cloudflare Edge WAF",
        slug: "cf-edge-waf-#{System.unique_integer([:positive])}",
        node_type: "waf_cdn",
        role: "security",
        provider: "Cloudflare",
        endpoint: "edge.shop.example.com",
        application_id: app.id
      }

      # Viewers cannot create infrastructure nodes
      assert {:error, :forbidden} = Inventory.create_infrastructure_node(attrs, actor: viewer)

      # Admin can create
      assert {:ok, node} = Inventory.create_infrastructure_node(attrs, actor: admin)
      assert node.node_type == "waf_cdn"
      assert node.role == "security"

      # Preloaded on get_application!/1 and filterable via list_infrastructure_nodes/1
      loaded_app = Inventory.get_application!(app.id)
      assert Enum.any?(loaded_app.infrastructure_nodes, &(&1.id == node.id))
      assert [listed] = Inventory.list_infrastructure_nodes(application_id: app.id)
      assert listed.id == node.id

      # Update and verify VersionActor recorded actor_id
      assert {:ok, updated} =
               Inventory.update_infrastructure_node(node, %{provider: "Cloudflare Enterprise"},
                 actor: admin
               )

      assert updated.provider == "Cloudflare Enterprise"

      versions = AshRunner.list_versions(InfrastructureNode.Version, node.id, load: [:actor])
      assert length(versions) >= 2
      assert hd(versions).actor_id == admin.id

      # Delete
      assert {:ok, _} = Inventory.delete_infrastructure_node(updated, actor: admin)
      assert Inventory.list_infrastructure_nodes(application_id: app.id) == []
    end

    test "rejects invalid node_type or role" do
      admin = user_fixture(%{role: :admin})
      app = build_app(admin)

      assert {:error, %Ecto.Changeset{}} =
               Inventory.create_infrastructure_node(
                 %{
                   name: "Bad Node",
                   slug: "bad-node-#{System.unique_integer([:positive])}",
                   node_type: "quantum_router",
                   role: "ingress",
                   application_id: app.id
                 },
                 actor: admin
               )
    end
  end
end
