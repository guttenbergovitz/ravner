defmodule Ravner.Inventory.AffectedDomainIdsTest do
  use Ravner.DataCase, async: true

  import Ecto.Query

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Inventory
  alias Ravner.Inventory.ProjectRepository
  alias Ravner.Repo

  # A repo scan must notify every domain whose security view it can change.

  defp admin_fixture, do: AccountsFixtures.user_fixture(%{role: :admin})

  defp repo_fixture(admin, attrs) do
    suffix = System.unique_integer([:positive])

    base = %{
      url: "https://bitbucket.org/t/aff-#{suffix}",
      provider: "bitbucket",
      external_id: "aff-#{suffix}",
      kind: "app"
    }

    {:ok, repo} = Inventory.create_project_repository(Map.merge(base, attrs), actor: admin)
    repo
  end

  test "includes the domain the repository is linked to directly, not unrelated domains" do
    admin = admin_fixture()
    linked = DomainsFixtures.domain_fixture()
    unrelated = DomainsFixtures.domain_fixture()

    repo = repo_fixture(admin, %{domain_id: linked.id})

    ids = Inventory.affected_domain_ids(repo)

    assert linked.id in ids
    refute unrelated.id in ids
  end

  test "includes sibling domains of the repository's project (project fallback)" do
    admin = admin_fixture()
    sibling = DomainsFixtures.domain_fixture()
    outsider = DomainsFixtures.domain_fixture()

    {:ok, org} =
      Inventory.create_organization(
        %{
          name: "aff-org-#{System.unique_integer([:positive])}",
          slug: "aff-org-#{System.unique_integer([:positive])}"
        },
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{
          name: "aff-p-#{System.unique_integer([:positive])}",
          slug: "aff-p-#{System.unique_integer([:positive])}",
          organization_id: org.id
        },
        actor: admin
      )

    from(d in Ravner.Domains.Domain, where: d.id == ^sibling.id)
    |> Repo.update_all(set: [project_id: project.id])

    repo = repo_fixture(admin, %{project_id: project.id})

    ids = Inventory.affected_domain_ids(repo)

    assert sibling.id in ids
    refute outsider.id in ids
  end
end
