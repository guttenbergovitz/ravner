defmodule Ravner.SecurityScans.PortfolioSharedRepoTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.SecurityScans
  alias Ravner.Scans.ProjectRepositorySecret

  # One repository shared by several domains (through their application) must count once in
  # the portfolio, not once per domain.
  test "a shared repo's secret and CVE are counted once across domains" do
    admin = AccountsFixtures.user_fixture()
    {:ok, admin} = admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Inventory.create_organization(%{name: "sh-#{suffix}", slug: "sh-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "sh-#{suffix}", slug: "sh-#{suffix}", organization_id: org.id},
        actor: admin
      )

    {:ok, app} =
      Inventory.create_application(
        %{name: "sh-#{suffix}", slug: "sh-#{suffix}", app_type: :web, project_id: project.id},
        actor: admin
      )

    attrs = %{project_id: project.id, application_id: app.id}
    d1 = DomainsFixtures.domain_fixture(attrs)
    d2 = DomainsFixtures.domain_fixture(attrs)
    d3 = DomainsFixtures.domain_fixture(attrs)

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          project_id: project.id,
          url: "https://bitbucket.org/t/shared-#{suffix}",
          provider: "bitbucket",
          external_id: "shared-#{suffix}",
          kind: "app",
          last_scanned_at: DateTime.utc_now() |> DateTime.truncate(:second)
        },
        actor: admin
      )

    {:ok, _} = Inventory.link_application_repository(app.id, repo.id, actor: admin)

    Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")

    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(%ProjectRepositorySecret{
      project_repository_id: repo.id,
      project_id: project.id,
      file_path: "shared.env",
      line_number: 1,
      rule_id: "k",
      rule_name: "Key",
      severity: "critical",
      fingerprint_sha256: :crypto.hash(:sha256, "shared-#{suffix}") |> Base.encode16(),
      masked_value: "x***y",
      status: "active",
      inserted_at: now,
      updated_at: now
    })

    portfolio = SecurityScans.portfolio_security_summary(domain_ids: [d1.id, d2.id, d3.id])

    assert portfolio.critical == 2
    assert portfolio.exposed_secrets_count == 1
    assert portfolio.total_findings == 2
    # Each domain still shows the shared repo on its card, so each is at risk.
    assert portfolio.domains_at_risk_count == 3
  end
end
