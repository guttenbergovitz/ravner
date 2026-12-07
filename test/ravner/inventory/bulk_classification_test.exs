defmodule Ravner.Inventory.BulkClassificationTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Domains
  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory
  alias Ravner.Inventory.{Application, Project}

  describe "bulk classification & triage summary" do
    test "bulk assigns projects (PM/PO/Org), applications (Project/Criticality/Custody/Docs), repositories, and domains with Ash policies & VersionActor" do
      admin = user_fixture(%{role: :admin})
      viewer = user_fixture(%{role: :viewer})
      opts = [actor: admin]
      uniq = System.unique_integer([:positive])

      {:ok, pm} =
        Inventory.create_person(
          %{first_name: "Marta", last_name: "PM", email: "pm@bulk.test"},
          opts
        )

      {:ok, po} =
        Inventory.create_person(
          %{first_name: "Tomasz", last_name: "PO", email: "po@bulk.test"},
          opts
        )

      {:ok, org1} =
        Inventory.create_organization(
          %{name: "Bulk Org 1 #{uniq}", slug: "bulk-org-1-#{uniq}", type: :internal},
          opts
        )

      {:ok, org} =
        Inventory.create_organization(
          %{name: "Bulk Org 2 #{uniq}", slug: "bulk-org-2-#{uniq}", type: :internal},
          opts
        )

      {:ok, p1} =
        Inventory.create_project(
          %{name: "P1 #{uniq}", slug: "p1-#{uniq}", organization_id: org1.id},
          opts
        )

      {:ok, p2} =
        Inventory.create_project(
          %{name: "P2 #{uniq}", slug: "p2-#{uniq}", organization_id: org1.id},
          opts
        )

      # Viewer is forbidden
      assert {:error, :forbidden} =
               Inventory.bulk_assign_projects([p1.id], %{project_manager_id: pm.id},
                 actor: viewer
               )

      # Empty attrs return :no_changes
      assert {:error, :no_changes} = Inventory.bulk_assign_projects([p1.id], %{}, opts)

      # Admin bulk assigns PM, PO, and Org to both projects
      assert {:ok, 2} =
               Inventory.bulk_assign_projects(
                 [p1.id, p2.id],
                 %{project_manager_id: pm.id, product_owner_id: po.id, organization_id: org.id},
                 opts
               )

      loaded_p1 = Inventory.get_project!(p1.id)
      assert loaded_p1.project_manager_id == pm.id
      assert loaded_p1.product_owner_id == po.id
      assert loaded_p1.organization_id == org.id

      # Audit trail records acting admin
      p1_versions = AshRunner.list_versions(Project.Version, p1.id, load: [:actor])
      assert hd(p1_versions).actor_id == admin.id

      # Applications bulk classification
      {:ok, app1} =
        Inventory.create_application(
          %{name: "App1 #{uniq}", slug: "app1-#{uniq}", app_type: "website"},
          opts
        )

      {:ok, app2} =
        Inventory.create_application(
          %{name: "App2 #{uniq}", slug: "app2-#{uniq}", app_type: "api"},
          opts
        )

      assert {:ok, 2} =
               Inventory.bulk_classify_applications(
                 [app1.id, app2.id],
                 %{
                   project_id: p1.id,
                   criticality: "mission_critical",
                   code_custody: "agency",
                   documentation_status: "partial"
                 },
                 opts
               )

      loaded_app1 = Inventory.get_application!(app1.id)
      assert loaded_app1.project_id == p1.id
      assert loaded_app1.criticality == "mission_critical"
      assert loaded_app1.code_custody == "agency"
      assert loaded_app1.documentation_status == "partial"

      app1_versions = AshRunner.list_versions(Application.Version, app1.id, load: [:actor])
      assert hd(app1_versions).actor_id == admin.id

      # Repositories bulk assign to project + application
      {:ok, r1} =
        Inventory.create_project_repository(
          %{
            url: "https://github.com/acme/bulk-r1-#{uniq}",
            provider: "github",
            project_id: p2.id
          },
          opts
        )

      {:ok, r2} =
        Inventory.create_project_repository(
          %{
            url: "https://github.com/acme/bulk-r2-#{uniq}",
            provider: "github",
            project_id: p2.id
          },
          opts
        )

      assert {:ok, 2} =
               Inventory.bulk_assign_repositories(
                 [r1.id, r2.id],
                 %{project_id: p1.id, application_id: app1.id, role: "backend"},
                 opts
               )

      linked_repos = Inventory.list_application_repositories(app1.id)
      assert MapSet.new(linked_repos, & &1.id) == MapSet.new([r1.id, r2.id])

      # Domains bulk attach to application
      {:ok, d1} = Domains.create_domain(%{name: "d1-#{uniq}.bulk.test"}, opts)
      {:ok, d2} = Domains.create_domain(%{name: "d2-#{uniq}.bulk.test"}, opts)

      assert {:ok, 2} = Domains.bulk_attach_application([d1.id, d2.id], app1.id, opts)
      mounted_domains = Inventory.list_application_domains(app1.id)
      assert length(mounted_domains) == 2

      # Triage summary reflects remaining unassigned domains
      summary = Inventory.triage_summary()
      assert summary.unassigned_domains >= 2
      assert is_integer(summary.total)
    end
  end
end
