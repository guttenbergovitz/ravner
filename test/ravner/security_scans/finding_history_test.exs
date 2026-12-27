defmodule Ravner.SecurityScans.FindingHistoryTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.FindingHistory
  alias Ravner.SecurityScans.Report

  setup do
    {:ok, domain: DomainsFixtures.domain_fixture()}
  end

  # One finished light scan: `status` is what its mail check reported.
  defp scan(domain, status, titles) do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name,
        coverage: %{"mode" => "light", "phases" => %{"mail" => %{"status" => status}}}
      })

    for title <- titles do
      {:ok, _} =
        SecurityScans.create_finding(%{
          security_scan_id: scan.id,
          severity: "medium",
          title: title,
          target: domain.name,
          detail: %{"source" => "mail_audit"}
        })
    end

    :ok = FindingHistory.record_domain_scan(scan)
  end

  defp row, do: Repo.one!(from h in FindingHistory, where: h.phase != "baseline")

  test "a problem that stays keeps its first date", %{domain: domain} do
    scan(domain, "ok", ["No SPF record"])
    earlier = ~U[2026-01-01 00:00:00Z]
    Repo.update_all(FindingHistory, set: [first_seen_at: earlier])

    scan(domain, "ok", ["No SPF record"])

    assert row().first_seen_at == earlier
    assert row().resolved_at == nil
  end

  test "it closes when a completed check no longer finds it, and reopens", %{domain: domain} do
    scan(domain, "ok", ["No SPF record"])
    scan(domain, "ok", [])
    assert row().resolved_at

    scan(domain, "ok", ["No SPF record"])
    assert %{resolved_at: nil, reopen_count: 1, reopened_at: %DateTime{}} = row()
  end

  test "a failed check closes nothing", %{domain: domain} do
    scan(domain, "ok", ["No SPF record"])
    scan(domain, "error", [])

    assert row().resolved_at == nil
  end

  test "the report says when a finding was first seen", %{domain: domain} do
    scan(domain, "ok", ["No SPF record"])
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    assert {:ok, %{findings: [%{first_seen_at: %DateTime{}, returned_at: nil}]}} =
             Report.for_domain(domain.id, admin)
  end

  test "repository problems close when their rows are gone" do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Inventory.create_organization(%{name: "fh-#{suffix}", slug: "fh-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "fh-#{suffix}", slug: "fh-#{suffix}", organization_id: org.id},
        actor: admin
      )

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          project_id: project.id,
          url: "https://bitbucket.org/t/fh-#{suffix}",
          provider: "bitbucket",
          external_id: "fh-#{suffix}",
          kind: "app"
        },
        actor: admin
      )

    Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")
    :ok = FindingHistory.record_repository(repo)
    assert %{resolved_at: nil, phase: "repo_sca", domain_id: nil} = row()

    Repo.delete_all(Ravner.Scans.ProjectRepositoryVulnerability)
    :ok = FindingHistory.record_repository(repo)
    assert row().resolved_at
  end
end
