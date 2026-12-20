defmodule Ravner.SecurityScans.PortfolioMatchesUnifiedTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.SecurityScans
  alias Ravner.Scans.ProjectRepositorySecret

  # The portfolio, the domain card and the report must count the same findings.
  test "portfolio severity counts equal the canonical set for the same domain" do
    admin = AccountsFixtures.user_fixture()

    {:ok, admin} =
      admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Inventory.create_organization(%{name: "o-#{suffix}", slug: "o-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "p-#{suffix}", slug: "p-#{suffix}", organization_id: org.id},
        actor: admin
      )

    domain = DomainsFixtures.domain_fixture(%{project_id: project.id})

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          domain_id: domain.id,
          project_id: project.id,
          url: "https://bitbucket.org/t/pf-#{suffix}",
          provider: "bitbucket",
          external_id: "pf-#{suffix}",
          kind: "app",
          last_scanned_at: DateTime.utc_now() |> DateTime.truncate(:second)
        },
        actor: admin
      )

    Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")
    Ravner.RepoVulnFixtures.add_vuln!(repo.id, "high")

    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(%ProjectRepositorySecret{
      project_repository_id: repo.id,
      project_id: project.id,
      file_path: "x.env",
      line_number: 1,
      rule_id: "k",
      rule_name: "Key",
      severity: "critical",
      fingerprint_sha256: :crypto.hash(:sha256, "pf-#{suffix}") |> Base.encode16(),
      masked_value: "x***y",
      status: "active",
      inserted_at: now,
      updated_at: now
    })

    unified = SecurityScans.unified_findings_for_domain(domain.id)
    portfolio = SecurityScans.portfolio_security_summary(domain_ids: [domain.id])

    assert portfolio.critical == Enum.count(unified, &(&1.severity == "critical"))
    assert portfolio.high == Enum.count(unified, &(&1.severity == "high"))
    assert portfolio.total_findings == length(unified)
    assert portfolio.exposed_secrets_count == 1
    assert portfolio.domains_at_risk_count == 1
  end

  test "repository stats come from live rows, not cached counters" do
    admin = AccountsFixtures.user_fixture()

    {:ok, admin} =
      admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Inventory.create_organization(%{name: "s-#{suffix}", slug: "s-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "s-#{suffix}", slug: "s-#{suffix}", organization_id: org.id},
        actor: admin
      )

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          project_id: project.id,
          url: "https://bitbucket.org/t/st-#{suffix}",
          provider: "bitbucket",
          external_id: "st-#{suffix}",
          kind: "app"
        },
        actor: admin
      )

    {:ok, _} =
      Inventory.update_project_repository(repo, %{critical_vuln_count: 9, secrets_count: 9},
        actor: admin
      )

    before = Inventory.repository_stats()
    assert before.critical_count == 0
    assert before.secrets_count == 0

    Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")
    assert Inventory.repository_stats().critical_count == 1
  end
end
