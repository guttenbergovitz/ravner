defmodule Ravner.Inventory.ProjectFallbackAffectedTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Inventory

  # A project-level fallback repo (no domain, no application) is resolved onto every
  # domain of its project (ADR 0012). A scan of that repo must therefore recalculate
  # all of those domains, not just the direct ones.
  test "repo change recalculates every domain it falls back onto" do
    admin = AccountsFixtures.user_fixture()

    {:ok, admin} =
      admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Ravner.Repo.update()

    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Inventory.create_organization(%{name: "org-#{suffix}", slug: "org-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "fallback-#{suffix}", slug: "fallback-#{suffix}", organization_id: org.id},
        actor: admin
      )

    d1 = DomainsFixtures.domain_fixture(%{project_id: project.id})
    d2 = DomainsFixtures.domain_fixture(%{project_id: project.id})

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          project_id: project.id,
          url: "https://bitbucket.org/testorg/shared-#{System.unique_integer([:positive])}",
          provider: "bitbucket",
          external_id: "shared-#{System.unique_integer([:positive])}",
          kind: "app"
        },
        actor: admin
      )

    affected = Inventory.list_affected_domain_ids_for_repository(repo)

    assert MapSet.new(affected) == MapSet.new([d1.id, d2.id])
  end
end

defmodule Ravner.Inventory.RepoChangeRecalcTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Domains.DomainMetadata
  alias Ravner.Inventory
  alias Ravner.Repo

  # A change to an unassigned repository still recalculates the project's domains, so a
  # domain that lost a repository is refreshed. Its findings do not lower their score.
  test "updating an unassigned repo recalculates project domains without charging them" do
    admin = AccountsFixtures.user_fixture()

    {:ok, admin} =
      admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Inventory.create_organization(%{name: "org-#{suffix}", slug: "org-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "p-#{suffix}", slug: "p-#{suffix}", organization_id: org.id},
        actor: admin
      )

    domain = DomainsFixtures.domain_fixture(%{project_id: project.id})

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          project_id: project.id,
          url: "https://bitbucket.org/testorg/r-#{suffix}",
          provider: "bitbucket",
          external_id: "r-#{suffix}",
          kind: "app"
        },
        actor: admin
      )

    Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")

    {:ok, _} =
      Inventory.update_project_repository(repo, %{scan_status: "vulnerable"}, actor: admin)

    meta = Repo.get_by(DomainMetadata, domain_id: domain.id)
    assert meta, "domain was not recalculated after a repo change"
    assert is_nil(meta.risk_score)
  end
end
