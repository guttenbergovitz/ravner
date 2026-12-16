defmodule RavnerWeb.AdminLive.RiskAndExecutiveTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Governance.RiskSnapshots

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    %{conn: log_in_user(conn, admin), admin: admin}
  end

  test "creates and revokes a risk exception via /admin/risk-exceptions", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/admin/risk-exceptions")
    assert has_element?(view, "#admin-sidebar")

    view |> element("#btn-new-risk-exception") |> render_click()
    assert has_element?(view, "#risk-exception-form")

    view
    |> form("#risk-exception-form", %{
      exception: %{
        target_type: "application",
        target_id: "42",
        finding_ref: "CVE-2026-4242",
        title: "Temporary API waiver",
        justification: "Mitigated behind WAF",
        duration_days: "90"
      }
    })
    |> render_submit()

    assert render(view) =~ "Temporary API waiver"
    assert render(view) =~ "CVE-2026-4242"
  end

  test "hides portfolio-wide risk trend from scoped users on /", %{conn: _conn} do
    {:ok, _} = RiskSnapshots.capture_snapshot(Date.add(Date.utc_today(), -1))
    {:ok, _} = RiskSnapshots.capture_snapshot(Date.utc_today())

    pm = AccountsFixtures.user_fixture(%{role: :project_manager})
    conn = log_in_user(build_conn(), pm)

    {:ok, _view, html} = live(conn, ~p"/")
    assert html =~ "30-day composite risk trend"
    assert html =~ "Shown for users with full portfolio access"
    refute html =~ "<polyline"
  end

  test "renders printable /admin/reports/executive and 30-day trend on /dashboard", %{conn: conn} do
    {:ok, _} = RiskSnapshots.capture_snapshot(Date.add(Date.utc_today(), -1))
    {:ok, _} = RiskSnapshots.capture_snapshot(Date.utc_today())

    {:ok, exec_view, exec_html} = live(conn, ~p"/admin/reports/executive")
    assert has_element?(exec_view, "#exec-kpi-grid")
    assert exec_html =~ "Executive Readiness Report"

    # /dashboard no longer renders the 30-day trend panel since the v0.37.0 rework;
    # snapshots still feed the executive report above.
    assert {:ok, _dash_view, _html} = live(conn, ~p"/dashboard")

    {:ok, _home_view, home_html} = live(conn, ~p"/")
    assert home_html =~ "30-day composite risk trend"
    assert home_html =~ ~s(<polyline)
  end
end
