defmodule Ravner.Accounts.DirectorySyncTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Accounts
  alias Ravner.Inventory

  describe "Person ChatOps handles and User <-> Person DirectorySync" do
    test "stores teams_handle, slack_handle, and telegram_handle on Person" do
      admin = user_fixture(%{role: :admin})
      uniq = System.unique_integer([:positive])

      {:ok, person} =
        Inventory.create_person(
          %{
            first_name: "Anna",
            last_name: "Nowak",
            email: "anna-#{uniq}@acme.test",
            teams_handle: "anna.nowak@acme.test",
            slack_handle: "@anowak",
            telegram_handle: "@anna_ops"
          },
          actor: admin
        )

      assert person.teams_handle == "anna.nowak@acme.test"
      assert person.slack_handle == "@anowak"
      assert person.telegram_handle == "@anna_ops"
    end

    test "ensure_person_for_user links existing Person by email or creates a new one" do
      admin = user_fixture(%{role: :admin})
      uniq = System.unique_integer([:positive])

      # 1. Existing unlinked Person with matching email gets linked
      {:ok, existing_person} =
        Inventory.create_person(
          %{first_name: "Jan", last_name: "Kowalski", email: "jan-#{uniq}@acme.test"},
          actor: admin
        )

      pm_user = user_fixture(%{role: :project_manager, email: "jan-#{uniq}@acme.test"})

      assert {:ok, linked} = Accounts.ensure_person_for_user(pm_user, actor: admin)
      assert linked.id == existing_person.id
      assert linked.user_id == pm_user.id

      # 2. User with no matching Person gets a new Person created
      fresh_user =
        user_fixture(%{
          role: :product_owner,
          name: "Maria Zielinska",
          email: "maria-#{uniq}@acme.test"
        })

      assert {:ok, created} = Accounts.ensure_person_for_user(fresh_user, actor: admin)
      assert created.first_name == "Maria"
      assert created.last_name == "Zielinska"
      assert created.user_id == fresh_user.id
    end

    test "auto_link_matching_people links unlinked people by email and user_scope_preview reflects assigned projects" do
      admin = user_fixture(%{role: :admin})
      uniq = System.unique_integer([:positive])

      pm_user = user_fixture(%{role: :project_manager, email: "auto-#{uniq}@acme.test"})

      {:ok, person} =
        Inventory.create_person(
          %{first_name: "Auto", last_name: "PM", email: "AUTO-#{uniq}@acme.test"},
          actor: admin
        )

      {:ok, org} =
        Inventory.create_organization(
          %{name: "Sync Org #{uniq}", slug: "sync-org-#{uniq}", type: :internal},
          actor: admin
        )

      {:ok, _project} =
        Inventory.create_project(
          %{
            name: "Sync Project #{uniq}",
            slug: "sync-proj-#{uniq}",
            organization_id: org.id,
            project_manager_id: person.id
          },
          actor: admin
        )

      assert {:ok, linked_count} = Accounts.auto_link_matching_people(actor: admin)
      assert linked_count >= 1

      preview = Accounts.user_scope_preview(pm_user)
      assert preview.global? == false
      assert preview.linked_person.id == person.id
      assert preview.projects_count == 1
    end
  end
end
