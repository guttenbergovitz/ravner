defmodule Ravner.Governance.RepositoryEvidenceTest do
  # Reads real rows: checks that supply_checks survives the JSONB round trip and
  # is counted from the latest scan only.
  use Ravner.DataCase, async: false

  alias Ravner.Governance.RepositoryEvidence
  alias Ravner.Repo
  alias Ravner.Scans.ProjectRepositoryScan

  defp repo!(external_id) do
    domain = Ravner.DomainsFixtures.domain_fixture()
    admin = Ravner.AccountsFixtures.user_fixture()
    {:ok, admin} = admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    {:ok, repo} =
      Ravner.Inventory.create_project_repository(
        %{
          domain_id: domain.id,
          url: "https://example.test/#{external_id}",
          provider: "bitbucket",
          external_id: external_id,
          kind: "api"
        },
        actor: admin
      )

    repo
  end

  defp scan!(repo, scanned_at, completeness, supply_checks) do
    Repo.insert!(%ProjectRepositoryScan{
      project_repository_id: repo.id,
      lock_file: "composer.lock",
      lock_file_hash: "h",
      input_kind: "lockfile",
      completeness: completeness,
      resolution: %{},
      coverage: %{},
      threat_intel: %{},
      totals: %{},
      supply_checks: supply_checks,
      scanned_at: scanned_at
    })
  end

  @clean_licence %{"license" => %{"coverage" => "complete", "findings" => []}}
  @copyleft_licence %{
    "license" => %{
      "coverage" => "complete",
      "findings" => [%{"name" => "x", "category" => "copyleft"}]
    }
  }

  test "counts complete licence and copyleft findings from stored JSON" do
    a = repo!("a")
    scan!(a, ~U[2026-12-01 10:00:00Z], "complete", @copyleft_licence)

    ev = RepositoryEvidence.summary()

    assert ev.licence_checked == 1
    assert ev.licence_copyleft == 1
  end

  test "only the latest scan counts: an older clean scan does not hide a newer copyleft one" do
    a = repo!("a")
    scan!(a, ~U[2026-11-01 10:00:00Z], "complete", @clean_licence)
    scan!(a, ~U[2026-12-01 10:00:00Z], "complete", @copyleft_licence)

    assert RepositoryEvidence.summary().licence_copyleft == 1
  end

  test "a scan from before the checks existed counts as not checked" do
    a = repo!("a")
    scan!(a, ~U[2026-12-01 10:00:00Z], "complete", %{})

    ev = RepositoryEvidence.summary()

    assert ev.licence_checked == 0
    assert ev.iac_checked == 0
  end

  test "IaC issues are counted by severity from the latest scan" do
    a = repo!("a")

    scan!(a, ~U[2026-12-01 10:00:00Z], "partial", %{
      "iac" => %{
        "coverage" => "partial",
        "issues" => [
          %{"severity" => "high", "rule" => "DOCKER-001"},
          %{"severity" => "medium", "rule" => "DOCKER-002"}
        ]
      }
    })

    ev = RepositoryEvidence.summary()

    assert ev.iac_high == 1
    assert ev.iac_medium == 1
    assert ev.iac_checked == 0
  end

  describe "KEV deadlines" do
    defp kev_vuln!(repo, cve, due) do
      Repo.insert!(%Ravner.Scans.ProjectRepositoryVulnerability{
        project_repository_id: repo.id,
        ecosystem: "Hex",
        package_name: "plug",
        package_version: "1.14.0",
        cve_id: cve,
        osv_id: "GHSA-#{cve}",
        severity: "critical",
        kev_status: "listed",
        kev_due_date: due,
        accepted_risk: false
      })
    end

    test "counts only open KEV findings past their due date as overdue" do
      repo = repo!("deadlines")
      kev_vuln!(repo, "CVE-2026-9001", ~D[2026-01-01])
      kev_vuln!(repo, "CVE-2026-9002", ~D[2099-01-01])

      ev = RepositoryEvidence.summary()

      assert ev.kev_listed_open == 2
      assert ev.kev_overdue == 1
    end
  end

  # Accepted risk is a label, not a reduction of exposure: KEV counts keep accepted rows.
  test "an accepted KEV-listed vulnerability still counts as open exposure" do
    repo = repo!("accepted-kev")

    Repo.insert!(%Ravner.Scans.ProjectRepositoryVulnerability{
      project_repository_id: repo.id,
      ecosystem: "npm",
      package_name: "lodash",
      package_version: "4.17.20",
      severity: "critical",
      cve_id: "CVE-2021-23337",
      osv_id: "GHSA-p6mc-m468-83gw",
      kev_status: "listed",
      kev_due_date: ~D[2020-01-01],
      accepted_risk: true,
      policy_decision: "ALLOW"
    })

    ev = RepositoryEvidence.summary()

    assert ev.kev_listed_open == 1
    assert ev.kev_overdue == 1
  end
end
