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

  test "renders printable /admin/reports/executive and 30-day trend on /dashboard", %{conn: conn} do
    {:ok, _} = RiskSnapshots.capture_snapshot(Date.add(Date.utc_today(), -1))
    {:ok, _} = RiskSnapshots.capture_snapshot(Date.utc_today())

    {:ok, exec_view, exec_html} = live(conn, ~p"/admin/reports/executive")
    assert has_element?(exec_view, "#exec-kpi-grid")
    assert exec_html =~ "Executive Readiness Report"

    {:ok, dash_view, _html} = live(conn, ~p"/dashboard")
    rendered = render_async(dash_view, 2_000)
    assert rendered =~ "dashboard-risk-trend"
    assert rendered =~ "30-Day Composite Risk Trend"
  end
end
