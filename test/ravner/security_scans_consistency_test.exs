defmodule Ravner.SecurityScansConsistencyTest do
  use Ravner.DataCase, async: true

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.Scans.ProjectRepositorySecret
  alias Ravner.Scans.ProjectRepositoryVulnerability
  alias Ravner.Scans.SecretsScanner
  alias Ravner.SecurityScans

  defp create_repo(attrs) do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    suffix = System.unique_integer([:positive])

    {:ok, repo} =
      Inventory.create_project_repository(
        Map.merge(
          %{
            url: "https://github.com/acme/repo-#{suffix}",
            external_id: "acme/repo-#{suffix}",
            kind: "api",
            provider: "github"
          },
          attrs
        ),
        actor: admin
      )

    repo
  end

  describe "unified_findings_for_domain/1 & severity_counts_for_domain/1 (ADR 0026)" do
    test "deduplicates overlapping passive osv.dev and lockfile repo_sca CVEs and keeps surface findings intact" do
      domain = DomainsFixtures.domain_fixture(%{name: "dedup-shop.example.com"})

      {:ok, light_scan} =
        SecurityScans.create_scan(%{
          domain_id: domain.id,
          tool: "light_scan",
          status: "completed",
          target: domain.name,
          summary: "2 findings"
        })

      {:ok, _} =
        SecurityScans.create_finding(%{
          security_scan_id: light_scan.id,
          severity: "medium",
          title: "Missing HSTS Header",
          target: domain.name,
          detail: %{"source" => "headers_audit", "header" => "Strict-Transport-Security"}
        })

      {:ok, _} =
        SecurityScans.create_finding(%{
          security_scan_id: light_scan.id,
          severity: "critical",
          title: "CVE-2025-11111 — next v14.1.0: SSRF",
          target: domain.name,
          detail: %{
            "source" => "osv.dev",
            "cve" => "CVE-2025-11111",
            "osv_id" => "GHSA-aaaa-bbbb-cccc"
          }
        })

      repo = create_repo(%{domain_id: domain.id})

      Repo.insert!(%ProjectRepositoryVulnerability{
        project_repository_id: repo.id,
        ecosystem: "npm",
        package_name: "next",
        package_version: "14.1.0",
        cve_id: "CVE-2025-11111",
        osv_id: "GHSA-aaaa-bbbb-cccc",
        severity: "critical",
        summary: "SSRF in Next.js",
        fixed_version: "14.2.0",
        manifest_file: "package-lock.json"
      })

      unified = SecurityScans.unified_findings_for_domain(domain.id)
      assert length(unified) == 2

      cve_findings = Enum.filter(unified, &(&1.detail["cve"] == "CVE-2025-11111"))
      assert length(cve_findings) == 1
      assert hd(cve_findings).detail["source"] == "repo_sca"

      assert Enum.any?(unified, &(&1.title == "Missing HSTS Header"))

      assert SecurityScans.severity_counts_for_domain(domain.id) ==
               %{critical: 1, high: 0, medium: 1, low: 0, info: 0}
    end
  end

  describe "SecretsScanner auto-resolve & single-line deduplication" do
    test "auto-resolves removed secrets on rescan" do
      domain = DomainsFixtures.domain_fixture(%{name: "secrets-lifecycle.example.com"})
      repo = create_repo(%{domain_id: domain.id})

      {:ok, %{secrets: initial}} =
        SecretsScanner.scan_repository(repo,
          files: %{".env" => "AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE\n"}
        )

      assert [%{status: "active"} = secret] = initial

      {:ok, %{repository: updated_repo}} =
        SecretsScanner.scan_repository(repo, files: %{".env" => "APP_ENV=production\n"})

      assert updated_repo.secrets_count == 0
      assert Repo.get!(ProjectRepositorySecret, secret.id).status == "resolved"
    end

    test "does not double-match a single line with both a regex rule and high_entropy_secret" do
      line = ~s(GITHUB_TOKEN="ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890")
      findings = SecretsScanner.scan_content(line, ".env")

      assert length(findings) == 1
      assert hd(findings).rule_id == "github_pat"
    end
  end
end
