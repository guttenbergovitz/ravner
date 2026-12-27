defmodule RavnerWeb.DomainLive.SecurityReportTest do
  @moduledoc """
  Tests for the dedicated DomainLive.SecurityReport page.
  """
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.SecurityScans

  setup %{conn: conn} do
    domain = DomainsFixtures.domain_fixture()
    user = AccountsFixtures.user_fixture(%{role: :admin})
    conn = log_in_user(conn, user)

    {:ok, conn: conn, domain: domain, user: user}
  end

  test "renders security report page with tabs and metrics", %{conn: conn, domain: domain} do
    {:ok, view, html} = live(conn, ~p"/domains/#{domain.id}/security")

    assert html =~ "Security &amp; Threat Report"
    assert html =~ domain.name
    assert has_element?(view, "#run-security-scan-btn")
    assert has_element?(view, "#run-breach-scan-btn")

    # Tabs exist
    assert has_element?(view, "button[phx-click='set_tab'][phx-value-tab='all']")
    assert has_element?(view, "button[phx-click='set_tab'][phx-value-tab='cves']")
    assert has_element?(view, "button[phx-click='set_tab'][phx-value-tab='exposures']")
    assert has_element?(view, "button[phx-click='set_tab'][phx-value-tab='tls_headers']")
    assert has_element?(view, "button[phx-click='set_tab'][phx-value-tab='ports']")
    assert has_element?(view, "button[phx-click='set_tab'][phx-value-tab='breach']")
    assert has_element?(view, "button[phx-click='set_tab'][phx-value-tab='history']")
  end

  test "lists an osv.dev finding under CVEs even without a CVE or GHSA id in the title", %{
    conn: conn,
    domain: domain
  } do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name
      })

    {:ok, finding} =
      SecurityScans.create_finding(%{
        security_scan_id: scan.id,
        severity: "high",
        title: "PYSEC-2024-1 — example package",
        detail: %{"source" => "osv.dev"}
      })

    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}/security")

    view
    |> element("button[phx-click='set_tab'][phx-value-tab='cves']")
    |> render_click()

    assert has_element?(view, "#finding-#{finding.id}")
  end

  test "displays findings and supports tab switching and searching", %{conn: conn, domain: domain} do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name,
        summary: "1 finding detected"
      })

    {:ok, finding} =
      SecurityScans.create_finding(%{
        security_scan_id: scan.id,
        severity: "critical",
        title: "Exposed Environment Configuration (.env)",
        target: "https://#{domain.name}/.env",
        detail: %{
          "source" => "curated_probes",
          "category" => "secrets",
          "description" => "Publicly accessible .env file",
          "evidence" => "DB_PASSWORD=secret"
        }
      })

    {:ok, view, html} = live(conn, ~p"/domains/#{domain.id}/security")

    assert html =~ "Exposed Environment Configuration (.env)"
    assert has_element?(view, "#finding-#{finding.id}")

    # Switch to Exposures tab
    view
    |> element("button[phx-click='set_tab'][phx-value-tab='exposures']")
    |> render_click()

    assert has_element?(view, "#finding-#{finding.id}")

    # Switch to CVEs tab (finding should not be in CVEs)
    view
    |> element("button[phx-click='set_tab'][phx-value-tab='cves']")
    |> render_click()

    refute has_element?(view, "#finding-#{finding.id}")

    # Back to all tab and test modal selection
    view
    |> element("button[phx-click='set_tab'][phx-value-tab='all']")
    |> render_click()

    view
    |> element("#finding-#{finding.id}")
    |> render_click()

    assert render(view) =~ "Publicly accessible .env file"
    assert render(view) =~ "DB_PASSWORD=secret"
  end

  test "displays dark web breach intelligence tab", %{conn: conn, domain: domain} do
    stats = %{
      heat: "hot",
      heat_label: "Hot",
      employees: 2,
      users: 10,
      stealer_families: ["RedLine", "Lumma"],
      targeted_urls: ["https://vpn.#{domain.name}"]
    }

    {:ok, _scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "breach_lookup",
        status: "completed",
        target: domain.name,
        raw_output: Jason.encode!(stats),
        summary: "Hot: 2 compromised employees, 10 users"
      })

    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}/security")

    view
    |> element("button[phx-click='set_tab'][phx-value-tab='breach']")
    |> render_click()

    html = render(view)
    assert html =~ "Dark Web Infostealer &amp; Compromised Credential Intelligence"
    assert html =~ "RedLine"
    assert html =~ "Lumma"
    assert html =~ "https://vpn.#{domain.name}"
  end

  test "triggers repository dependency scan via header button", %{conn: conn, domain: domain} do
    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}/security")

    assert has_element?(view, "#run-repo-scan-btn")

    view
    |> element("#run-repo-scan-btn")
    |> render_click()

    render_async(view, 2_000)

    # No repository is attached, so nothing was scanned: that must not read as clean.
    html = render(view)
    assert html =~ "No repository was scanned"
    refute html =~ "(Clean)"
  end

  test "displays repository SCA vulnerabilities in CVE tab", %{conn: conn, domain: domain} do
    admin = Ravner.AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, repo} =
      Ravner.Inventory.create_project_repository(
        %{
          domain_id: domain.id,
          url: "https://bitbucket.org/acme/portal-api",
          external_id: "acme/portal-api",
          provider: "bitbucket",
          kind: "api"
        },
        actor: admin
      )

    vuln =
      Ravner.Repo.insert!(%Ravner.Scans.ProjectRepositoryVulnerability{
        project_repository_id: repo.id,
        ecosystem: "Packagist",
        package_name: "zlib",
        package_version: "1.2.11",
        cve_id: "CVE-2023-45853",
        osv_id: "GHSA-test-45853",
        severity: "critical",
        summary: "Minizip integer overflow",
        fixed_version: "1.3",
        manifest_file: "composer.lock"
      })

    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}/security")

    # Switch to CVE tab
    view
    |> element("button[phx-click='set_tab'][phx-value-tab='cves']")
    |> render_click()

    assert has_element?(view, "#finding-repo-vuln-#{vuln.id}")
    assert render(view) =~ "CVE-2023-45853"
    assert render(view) =~ "Repo SCA"
  end

  defp scan_with(domain, findings) do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name
      })

    Enum.map(findings, fn attrs ->
      {:ok, finding} =
        SecurityScans.create_finding(Map.put(attrs, :security_scan_id, scan.id))

      finding
    end)
  end

  test "a scanner finding without a source is under CVEs & Vulnerabilities", %{
    conn: conn,
    domain: domain
  } do
    [finding] =
      scan_with(domain, [
        %{severity: "high", title: "Misconfigured panel", detail: %{"template-id" => "x"}}
      ])

    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}/security?tab=cves")

    assert has_element?(view, "#finding-#{finding.id}")
  end

  test "severity pills count what the search shows", %{conn: conn, domain: domain} do
    scan_with(domain, [
      %{severity: "high", title: "alpha issue"},
      %{severity: "high", title: "beta issue"}
    ])

    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}/security")
    pill = "button[phx-value-severity='high']"

    assert view |> element(pill) |> render() =~ "(2)"
    render_hook(view, "search", %{"q" => "alpha"})
    assert view |> element(pill) |> render() =~ "(1)"
  end

  test "info findings are counted", %{domain: domain} do
    scan_with(domain, [%{severity: "info", title: "Server header disclosed"}])

    assert SecurityScans.severity_counts_for_domain(domain.id).info == 1
  end

  test "an advisory known under an alias is listed once", %{domain: domain} do
    repo_finding = %{
      severity: "high",
      title: "GHSA-aaaa — pkg",
      detail: %{"source" => "osv.dev", "osv_id" => "PYSEC-9", "aliases" => ["GHSA-aaaa"]}
    }

    scan_with(domain, [repo_finding])

    {:ok, project_repo} =
      Ravner.Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/aliased",
          external_id: "acme/aliased",
          kind: "api",
          provider: "github",
          domain_id: domain.id
        },
        actor: AccountsFixtures.user_fixture(%{role: :admin})
      )

    Ravner.Repo.insert!(%Ravner.Scans.ProjectRepositoryVulnerability{
      project_repository_id: project_repo.id,
      package_name: "pkg",
      package_version: "1.0.0",
      ecosystem: "PyPI",
      cve_id: "GHSA-aaaa",
      osv_id: "GHSA-aaaa",
      severity: "high",
      summary: "Aliased advisory",
      manifest_file: "requirements.txt"
    })

    assert [%{detail: %{"source" => "repo_sca"}}] =
             SecurityScans.unified_findings_for_domain(domain.id)
  end
end
