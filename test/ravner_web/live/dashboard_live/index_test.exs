defmodule RavnerWeb.DashboardLive.IndexTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.SecurityScans

  describe "dashboard liveview" do
    setup %{conn: conn} do
      admin = AccountsFixtures.user_fixture(%{role: :admin})
      conn = log_in_user(conn, admin)
      {:ok, conn: conn, admin: admin}
    end

    test "renders dashboard with tabs navigation", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/dashboard")

      assert html =~ "Portfolio analysis"
      assert has_element?(view, "#dashboard-tab-security")
      assert has_element?(view, "button[phx-value-tab='risks']")
    end

    # Regression: a critical finding from an attached repository has no inserted_at.
    # The Recent Threat Detections card used to crash formatting it.
    test "security tab renders a critical repository finding without crashing", %{conn: conn} do
      suffix = System.unique_integer([:positive])
      admin = AccountsFixtures.user_fixture(%{role: :admin})

      {:ok, org} =
        Ravner.Inventory.create_organization(%{name: "rt-#{suffix}", slug: "rt-#{suffix}"},
          actor: admin
        )

      {:ok, project} =
        Ravner.Inventory.create_project(
          %{name: "rt-#{suffix}", slug: "rt-#{suffix}", organization_id: org.id},
          actor: admin
        )

      domain =
        DomainsFixtures.domain_fixture(%{
          name: "rt-#{suffix}.example.com",
          project_id: project.id
        })

      {:ok, repo} =
        Ravner.Inventory.create_project_repository(
          %{
            project_id: project.id,
            domain_id: domain.id,
            url: "https://bitbucket.org/t/rt-#{suffix}",
            provider: "bitbucket",
            external_id: "rt-#{suffix}",
            kind: "app",
            last_scanned_at: DateTime.utc_now() |> DateTime.truncate(:second)
          },
          actor: admin
        )

      Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")

      {:ok, view, _html} = live(conn, ~p"/dashboard")

      view
      |> element("button[phx-click='select_tab'][phx-value-tab='security']")
      |> render_click()

      html = render_async(view, 5_000)
      assert html =~ "Recent Threat Detections"
      assert html =~ domain.name
    end

    test "switches to security tab and displays threat posture", %{conn: conn} do
      domain = DomainsFixtures.domain_fixture(%{name: "sec-test.example.com"})

      {:ok, scan} =
        SecurityScans.create_scan(%{
          domain_id: domain.id,
          tool: "security_scan",
          status: "completed",
          target: domain.name
        })

      SecurityScans.create_findings_batch(scan.id, [
        %{
          severity: "critical",
          title: "Exposed .env configuration file",
          target: "https://sec-test.example.com/.env",
          detail: %{"cve" => "CWE-200"}
        },
        %{
          severity: "high",
          title: "Deprecated TLS 1.0 Negotiated",
          target: "sec-test.example.com:443",
          detail: %{"cve" => "CWE-326"}
        }
      ])

      {:ok, view, _html} = live(conn, ~p"/dashboard")

      # Should show high-risk security alert banner on risks tab once async assigns resolve
      assert render_async(view, 5_000) =~ "High Risk Security Vulnerabilities Detected"

      # Click "Inspect Threats" from the alert banner
      view
      |> element("button[phx-click='select_tab'][phx-value-tab='security']", "Inspect Threats")
      |> render_click()

      content = render_async(view, 5_000)
      assert content =~ "Portfolio Severity Distribution"
      assert content =~ "Priority Remediation: Vulnerable Domains"
      assert content =~ "sec-test.example.com"
      assert content =~ "Exposed .env configuration file"
      assert content =~ "Deprecated TLS 1.0 Negotiated"
    end

    test "renders empty state when no security vulnerabilities exist", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/dashboard")
      _ = render_async(view, 5_000)

      view
      |> element("#dashboard-tab-security")
      |> render_click()

      content = render_async(view, 5_000)
      assert content =~ "No active vulnerabilities detected!"
      assert content =~ "Run Bulk Security Scan"
    end

    test "lazily loads uptime summary only when the uptime tab is selected", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/dashboard")
      _ = render_async(view, 5_000)

      view
      |> element("button[phx-value-tab='uptime']")
      |> render_click()

      content = render_async(view, 5_000)
      assert content =~ "Monitored"
      assert content =~ "Avg Uptime (30d)"
    end
  end

  describe "critical threats tile" do
    setup %{conn: conn} do
      admin = AccountsFixtures.user_fixture(%{role: :admin})
      {:ok, conn: log_in_user(conn, admin)}
    end

    test "says no critical threats only once the summary is loaded and empty", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/dashboard")
      html = render_async(view, 1_000)

      assert html =~ "No critical threats"
      refute html =~ "Checking threat data"
      refute html =~ "Threat data unavailable"
    end

    test "a critical finding is shown as a review item, not as no threats", %{conn: conn} do
      domain = DomainsFixtures.domain_fixture()

      {:ok, scan} =
        SecurityScans.create_scan(%{
          domain_id: domain.id,
          tool: "light_scan",
          status: "completed",
          target: domain.name,
          summary: "1 finding detected"
        })

      {:ok, _} =
        SecurityScans.create_finding(%{
          security_scan_id: scan.id,
          severity: "critical",
          title: "Exposed secret",
          target: "https://#{domain.name}/.env",
          detail: %{"source" => "curated_probes", "category" => "secrets", "description" => "x"}
        })

      {:ok, view, _html} = live(conn, ~p"/dashboard")
      html = render_async(view, 2_000)

      assert html =~ "Review critical findings"
      refute html =~ "No critical threats"
    end
  end
end
