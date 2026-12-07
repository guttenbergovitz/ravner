defmodule Ravner.Inventory.TechnicalOwnersTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.Architecture.TopologyGraph
  alias Ravner.Inventory
  alias Ravner.Notifications.{AudienceResolver, Rule}

  setup do
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, brand} = Inventory.create_brand(%{name: "TechBrand", slug: "tech-brand"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "TechOrg", slug: "tech-org", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Core Platform", slug: "core-platform", organization_id: org.id},
        actor: admin
      )

    {:ok, tech_lead} =
      Inventory.create_person(
        %{
          first_name: "Piotr",
          last_name: "Kowalski",
          email: "piotr.kowalski@example.com",
          phone: "+48500111222",
          teams_handle: "piotr.k@corp.example"
        },
        actor: admin
      )

    {:ok, backup} =
      Inventory.create_person(
        %{
          first_name: "Katarzyna",
          last_name: "Nowak",
          email: "katarzyna.nowak@example.com"
        },
        actor: admin
      )

    %{admin: admin, project: project, tech_lead: tech_lead, backup: backup}
  end

  test "assigns technical_owner and backup_contact to Application and exposes them in TopologyGraph",
       %{admin: admin, project: project, tech_lead: tech_lead, backup: backup} do
    {:ok, app} =
      Inventory.create_application(
        %{
          name: "Billing API",
          slug: "billing-api",
          app_type: "api",
          criticality: "mission_critical",
          project_id: project.id,
          technical_owner_id: tech_lead.id,
          backup_contact_id: backup.id
        },
        actor: admin
      )

    loaded = Inventory.get_application!(app.id)
    assert loaded.technical_owner.id == tech_lead.id
    assert loaded.backup_contact.id == backup.id

    graph = TopologyGraph.build_for_application(app.id)
    core_node = Enum.find(graph.nodes, &(&1.kind == "application"))
    assert core_node.meta.technical_owner == "Piotr Kowalski"
    refute Enum.any?(graph.readiness_gaps, &(&1.code == "missing_technical_owner"))

    # Removing technical_owner raises missing_technical_owner readiness gap
    {:ok, _updated} =
      Inventory.update_application(loaded, %{technical_owner_id: nil}, actor: admin)

    graph_without_owner = TopologyGraph.build_for_application(app.id)
    assert Enum.any?(graph_without_owner.readiness_gaps, &(&1.code == "missing_technical_owner"))
  end

  test "assigns technical_owner to ProjectRepository and resolves in AudienceResolver", %{
    admin: admin,
    project: project,
    tech_lead: tech_lead
  } do
    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/billing-api",
          kind: "api",
          provider: "github",
          project_id: project.id,
          technical_owner_id: tech_lead.id
        },
        actor: admin
      )

    [loaded_repo] = Inventory.list_project_repositories(project.id)
    assert loaded_repo.id == repo.id
    assert loaded_repo.technical_owner.id == tech_lead.id

    rule = %Rule{
      event_type: "secret_leak",
      enabled: true,
      channels: ["email"],
      notify_functional_owners: true,
      notify_business_owners: false,
      notify_security_admins: false,
      business_escalation_minutes: 0
    }

    audience = AudienceResolver.resolve(%{project_repository_id: repo.id}, rule)
    assert "piotr.kowalski@example.com" in audience.functional_emails
  end
end
