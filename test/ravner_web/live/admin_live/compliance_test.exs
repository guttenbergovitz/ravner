defmodule RavnerWeb.AdminLive.ComplianceTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DeliverySettings
  alias Ravner.Governance.ComplianceEvaluator

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    %{conn: log_in_user(conn, admin), admin: admin}
  end

  describe "ComplianceEvaluator" do
    test "evaluates all 12 controls and filters by framework" do
      all_eval = ComplianceEvaluator.evaluate()
      assert length(all_eval.controls) == 12
      assert all_eval.overall_score >= 0 and all_eval.overall_score <= 100

      iso_eval = ComplianceEvaluator.evaluate(framework: "iso27001")
      assert iso_eval.controls != []
      assert Enum.all?(iso_eval.controls, &Map.has_key?(&1.frameworks, :iso27001))

      nis2_eval = ComplianceEvaluator.evaluate(framework: "nis2")
      assert nis2_eval.controls != []
      assert Enum.all?(nis2_eval.controls, &Map.has_key?(&1.frameworks, :nis2))

      dora_eval = ComplianceEvaluator.evaluate(framework: "dora")
      assert dora_eval.controls != []
      assert Enum.all?(dora_eval.controls, &Map.has_key?(&1.frameworks, :dora))
    end

    test "renders markdown audit pack" do
      eval = ComplianceEvaluator.evaluate(framework: "nis2")
      md = ComplianceEvaluator.to_markdown(eval)

      assert md =~ "# Ravner Compliance Readiness Audit Pack"
      assert md =~ "NIS2"
      assert md =~ "Overall Readiness"
    end
  end

  describe "AdminLive.Compliance" do
    test "renders compliance dashboard, framework tabs, status filters, and audit pack export", %{
      conn: conn
    } do
      {:ok, view, html} = live(conn, ~p"/admin/compliance")
      assert has_element?(view, "#admin-sidebar")
      assert has_element?(view, "#compliance-summary-bar")
      assert has_element?(view, "#btn-export-audit-pack")
      assert html =~ "Compliance Readiness"

      view |> element("#compliance-fw-nis2") |> render_click()
      assert has_element?(view, "#compliance-summary-bar")

      view |> element("#compliance-st-fail") |> render_click()
      assert has_element?(view, "#compliance-summary-bar")

      view |> element("#btn-export-audit-pack") |> render_click()
      assert_push_event(view, "download_csv", %{filename: filename, content: content})
      assert filename =~ "ravner-compliance-nis2-"
      assert content =~ "# Ravner Compliance Readiness Audit Pack"
    end
  end

  describe "1-click remediation actions (ADR 0023)" do
    test "prefills and opens risk exception form from query params", %{conn: conn} do
      {:ok, view, html} =
        live(
          conn,
          ~p"/admin/risk-exceptions?target_type=application&target_id=42&finding_ref=missing_technical_owner&title=Missing+owner"
        )

      assert has_element?(view, "#risk-exception-form")
      assert html =~ "missing_technical_owner"
      assert html =~ "Missing owner"
    end

    test "toggles weekly executive digest on /admin/settings/notifications", %{conn: conn} do
      DeliverySettings.set("weekly_digest_enabled", "false")

      {:ok, view, _html} = live(conn, ~p"/admin/settings/notifications")
      assert has_element?(view, "#weekly-digest-card")
      assert has_element?(view, "#btn-toggle-weekly-digest")

      view |> element("#btn-toggle-weekly-digest") |> render_click()
      assert DeliverySettings.get("weekly_digest_enabled") == "true"

      view |> element("#btn-toggle-weekly-digest") |> render_click()
      assert DeliverySettings.get("weekly_digest_enabled") == "false"
    end
  end
end
