defmodule Ravner.Governance.RiskScoreSourcesTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Governance.RiskScore
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.Scans.ProjectRepositorySecret

  setup do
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
    %{admin: admin, project: project, domain: domain, suffix: suffix}
  end

  defp repo!(%{admin: admin, project: project, domain: domain, suffix: suffix}, attrs \\ %{}) do
    {:ok, repo} =
      Inventory.create_project_repository(
        Map.merge(
          %{
            domain_id: domain.id,
            url: "https://bitbucket.org/t/r-#{suffix}-#{System.unique_integer([:positive])}",
            provider: "bitbucket",
            external_id: "r-#{System.unique_integer([:positive])}",
            kind: "app",
            project_id: project.id,
            last_scanned_at: DateTime.utc_now() |> DateTime.truncate(:second)
          },
          attrs
        ),
        actor: admin
      )

    repo
  end

  # Cached counters are not findings. Writing them must not move the score.
  test "cached repository counters do not change the risk score", ctx do
    repo = repo!(ctx)
    {:ok, baseline} = RiskScore.recalculate_for_domain(ctx.domain.id)

    {:ok, _} =
      Inventory.update_project_repository(repo, %{critical_vuln_count: 3, high_vuln_count: 4},
        actor: ctx.admin
      )

    {:ok, after_counters} = RiskScore.recalculate_for_domain(ctx.domain.id)

    assert after_counters.overall_score == baseline.overall_score
    assert after_counters.deductions.vulnerabilities == 0
  end

  # Secrets found without any SCA run still count against the score.
  test "secrets without an SCA scan are still deducted", ctx do
    repo = repo!(ctx, %{last_scanned_at: nil})
    {:ok, baseline} = RiskScore.recalculate_for_domain(ctx.domain.id)

    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(%ProjectRepositorySecret{
      project_repository_id: repo.id,
      project_id: ctx.project.id,
      file_path: "a.env",
      line_number: 1,
      rule_id: "k",
      rule_name: "Key",
      severity: "critical",
      fingerprint_sha256:
        :crypto.hash(:sha256, "s-#{System.unique_integer()}") |> Base.encode16(),
      masked_value: "x***y",
      status: "active",
      inserted_at: now,
      updated_at: now
    })

    {:ok, with_secret} = RiskScore.recalculate_for_domain(ctx.domain.id)

    assert with_secret.deductions.secrets > baseline.deductions.secrets
    assert with_secret.deductions.secrets > 0
  end
end
