defmodule Ravner.SecurityScans.UnassignedRepositoriesTest do
  @moduledoc """
  A repository assigned only to a project belongs to no domain. Domains of the project point
  to it, and portfolio and project totals still count it, once.
  """
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Governance.RiskScore
  alias Ravner.Inventory
  alias Ravner.SecurityScans

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Inventory.create_organization(%{name: "un-#{suffix}", slug: "un-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "shop-#{suffix}", slug: "shop-#{suffix}", organization_id: org.id},
        actor: admin
      )

    d1 = DomainsFixtures.domain_fixture(%{project_id: project.id})
    d2 = DomainsFixtures.domain_fixture(%{project_id: project.id})

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          project_id: project.id,
          url: "https://bitbucket.org/t/payments-#{suffix}",
          provider: "bitbucket",
          external_id: "payments-#{suffix}",
          kind: "app",
          last_scanned_at: DateTime.utc_now() |> DateTime.truncate(:second)
        },
        actor: admin
      )

    Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")

    {:ok, conn: log_in_user(conn, admin), project: project, d1: d1, d2: d2, repo: repo}
  end

  test "a domain does not claim the findings and lists the repository instead", ctx do
    assert SecurityScans.unified_findings_for_domain(ctx.d1) == []

    assert [%{repository: repo, scanned?: true, vulnerabilities: %{"critical" => 1}, secrets: 0}] =
             SecurityScans.unassigned_repository_summary(ctx.d1)

    assert repo.id == ctx.repo.id
  end

  test "the portfolio counts them once and points at the project", ctx do
    summary = SecurityScans.portfolio_security_summary(domain_ids: [ctx.d1.id, ctx.d2.id])

    assert summary.critical == 1
    assert summary.total_findings == 1
    assert summary.domains_at_risk_count == 0

    assert [%{domain_id: nil, project_id: project_id}] = summary.recent_critical_findings
    assert project_id == ctx.project.id
  end

  test "compliance still reports them, once", _ctx do
    control =
      Enum.find(
        Ravner.Governance.ComplianceEvaluator.evaluate().controls,
        &(&1.id == "vulnerability_management")
      )

    assert control.status == :fail
    assert control.evidence =~ "1 critical and 0 high"
  end

  test "project risk includes them", ctx do
    assert RiskScore.calculate_for_project(ctx.project.id).overall_score < 100
  end

  test "domain page and report show the notice with a link to the repository", ctx do
    link = ~s(/ownership/projects/#{ctx.project.id}?tab=repositories&amp;repo=#{ctx.repo.id})

    for path <- [~p"/domains/#{ctx.d1.id}", ~p"/domains/#{ctx.d1.id}/security"] do
      {:ok, view, _html} = live(ctx.conn, path)
      html = view |> element("#unassigned-repositories") |> render()

      assert html =~ "1 critical"
      assert html =~ link
    end
  end

  test "the repository panel does not send the reader to the domain report", ctx do
    {:ok, _} =
      Inventory.update_project_repository(
        Inventory.get_project_repository!(ctx.repo.id),
        %{scan_status: "vulnerable", vulnerability_count: 1},
        actor: AccountsFixtures.user_fixture(%{role: :admin})
      )

    {:ok, view, _html} = live(ctx.conn, ~p"/domains/#{ctx.d1.id}")
    row = view |> element("#domain-repo-row-#{ctx.repo.id}") |> render()

    assert row =~ "/ownership/projects/#{ctx.project.id}"
    refute row =~ "/security?tab=cves"
    refute row =~ "Primary"
  end

  test "the link opens the repository details on the project page", ctx do
    {:ok, _view, html} =
      live(
        ctx.conn,
        ~p"/ownership/projects/#{ctx.project.id}?tab=repositories&repo=#{ctx.repo.id}"
      )

    assert html =~ "CVE-"
  end

  test "dashboard and landing page link such findings to the project", ctx do
    link = ~s(href="/ownership/projects/#{ctx.project.id}?tab=repositories)

    {:ok, landing, _html} = live(ctx.conn, ~p"/")
    assert render_async(landing, 1_000) =~ link

    {:ok, dashboard, _html} = live(ctx.conn, ~p"/dashboard")
    render_async(dashboard, 1_000)

    assert dashboard
           |> element("button[phx-value-tab='security']", "Security")
           |> render_click() =~ link
  end
end
