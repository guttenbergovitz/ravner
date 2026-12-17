defmodule RavnerWeb.AdminLive.ComplianceTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DeliverySettings
  alias Ravner.Governance.{ComplianceEvaluator, ComplianceScope}

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    %{conn: log_in_user(conn, admin), admin: admin}
  end

  describe "ComplianceEvaluator" do
    test "clause mappings match the reviewed analysis (docs/compliance)" do
      by_id =
        ComplianceEvaluator.evaluate()
        |> Map.fetch!(:controls)
        |> Map.new(&{&1.id, &1.frameworks})

      assert by_id["supply_chain_docs"].nis2 == "Art. 21(2)(a), (c)"
      assert by_id["supply_chain_docs"].dora == nil

      dora_ids = ComplianceEvaluator.evaluate("dora").controls |> Enum.map(& &1.id)
      assert dora_ids != []
      refute "supply_chain_docs" in dora_ids

      assert "supply_chain_docs" in (ComplianceEvaluator.evaluate("nis2").controls
                                     |> Enum.map(& &1.id))

      assert by_id["oidc_sso"].nis2 == "Art. 21(2)(i)"
      assert by_id["drift_and_trends"].nis2 == "Art. 21(2)(e), (f)"
      assert by_id["vulnerability_management"].dora == "Art. 9"
      assert by_id["asset_inventory"].nis2 == "Art. 21(2)(a), (i)"
    end

    test "evaluates all 16 controls and filters by framework" do
      all_eval = ComplianceEvaluator.evaluate()
      assert length(all_eval.controls) == 16
      assert all_eval.overall_score >= 0 and all_eval.overall_score <= 100

      iso_eval = ComplianceEvaluator.evaluate("iso27001")
      assert iso_eval.controls != []
      assert Enum.all?(iso_eval.controls, &Map.has_key?(&1.frameworks, :iso27001))

      nis2_eval = ComplianceEvaluator.evaluate("nis2")
      assert nis2_eval.controls != []
      assert Enum.all?(nis2_eval.controls, &(not is_nil(&1.frameworks.nis2)))

      dora_eval = ComplianceEvaluator.evaluate("dora")
      assert dora_eval.controls != []
      assert Enum.all?(dora_eval.controls, &Map.has_key?(&1.frameworks, :dora))
    end

    test "renders markdown audit pack" do
      eval = ComplianceEvaluator.evaluate("nis2")
      md = ComplianceEvaluator.to_markdown(eval)

      assert md =~ "# Ravner Compliance Readiness Audit Pack"
      assert md =~ "NIS2"
      assert md =~ "Overall Readiness"
    end
  end

  describe "repository SCA controls" do
    test "SBOM coverage passes only when every repository has complete evidence" do
      ev = %{total: 2, complete: 2, partial: 0, unverified: 0, never_scanned: 0}
      assert ComplianceEvaluator.sbom_coverage_status(ev) == :pass
    end

    test "SBOM coverage is partial when some but not all repositories are complete" do
      ev = %{total: 3, complete: 1, partial: 1, unverified: 1, never_scanned: 0}
      assert ComplianceEvaluator.sbom_coverage_status(ev) == :partial
    end

    test "SBOM coverage fails when no repository has complete evidence" do
      ev = %{total: 2, complete: 0, partial: 0, unverified: 2, never_scanned: 0}
      assert ComplianceEvaluator.sbom_coverage_status(ev) == :fail
    end

    test "KEV control fails on a KEV-listed finding past CISA's deadline" do
      ev = %{total: 1, kev_listed_open: 1, kev_overdue: 1, kev_unknown_open: 0, never_scanned: 0}
      assert ComplianceEvaluator.kev_remediation_status(ev) == :fail
    end

    test "KEV control is partial while an open KEV finding is still within its deadline" do
      ev = %{total: 1, kev_listed_open: 1, kev_overdue: 0, kev_unknown_open: 0, never_scanned: 0}
      assert ComplianceEvaluator.kev_remediation_status(ev) == :partial
    end

    test "the audit pack carries a risk exception section" do
      md = ComplianceEvaluator.to_markdown(ComplianceEvaluator.evaluate())

      assert md =~ "## Risk Exceptions"
      assert md =~ "**Active**:"
      assert md =~ "**Expiring within 30 days**:"
    end

    test "KEV control is partial, not pass, when KEV status could not be verified" do
      ev = %{total: 1, kev_listed_open: 0, kev_unknown_open: 2, never_scanned: 0}
      assert ComplianceEvaluator.kev_remediation_status(ev) == :partial
    end

    test "licence control is partial while a repository has no complete licence evidence" do
      ev = %{total: 2, licence_checked: 1, licence_copyleft: 0}
      assert ComplianceEvaluator.license_compliance_status(ev) == :partial
    end

    test "licence control is partial, not pass, when copyleft licences await review" do
      ev = %{total: 1, licence_checked: 1, licence_copyleft: 2}
      assert ComplianceEvaluator.license_compliance_status(ev) == :partial
    end

    test "licence control fails when no repository has complete licence evidence" do
      ev = %{total: 2, licence_checked: 0, licence_copyleft: 0}
      assert ComplianceEvaluator.license_compliance_status(ev) == :fail
    end

    test "licence control passes only when all repositories are complete and clear" do
      ev = %{total: 2, licence_checked: 2, licence_copyleft: 0}
      assert ComplianceEvaluator.license_compliance_status(ev) == :pass
    end

    test "IaC control fails on a high-severity issue, whatever the coverage" do
      ev = %{total: 1, iac_checked: 0, iac_high: 1}
      assert ComplianceEvaluator.iac_hygiene_status(ev) == :fail
    end

    test "IaC control cannot pass while workflow discovery leaves coverage partial" do
      ev = %{total: 1, iac_checked: 0, iac_high: 0}
      assert ComplianceEvaluator.iac_hygiene_status(ev) == :partial
    end

    test "KEV control is partial when every repository was never scanned" do
      ev = %{total: 2, kev_listed_open: 0, kev_unknown_open: 0, never_scanned: 2}
      assert ComplianceEvaluator.kev_remediation_status(ev) == :partial
    end
  end

  describe "regulatory scope" do
    test "out-of-scope framework has no controls and is flagged" do
      ComplianceScope.put("nis2", false, "below_size_threshold", "12 staff, EUR 2M turnover")

      eval = ComplianceEvaluator.evaluate("nis2")
      assert eval.out_of_scope
      assert eval.controls == []
      assert eval.scope["nis2"].basis == "below_size_threshold"
      assert eval.scope["nis2"].note == "12 staff, EUR 2M turnover"

      refute ComplianceEvaluator.evaluate("iso27001").out_of_scope
    end

    test "unassessed frameworks stay included in the all view" do
      assert ComplianceEvaluator.evaluate("all").controls |> length() == 16
    end

    test "all frameworks out of scope leaves no controls in the all view" do
      for fw <- ~w(iso27001 nis2 dora), do: ComplianceScope.put(fw, false, nil, nil)
      assert ComplianceEvaluator.evaluate("all").controls == []
    end

    test "admin saves scope from the screen and out-of-scope state renders", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/admin/compliance")
      assert has_element?(view, "#compliance-scope-card")
      refute has_element?(view, "#compliance-out-of-scope")

      view
      |> form("#compliance-scope-nis2", %{
        "scope" => %{
          "framework" => "nis2",
          "applicable" => "false",
          "basis" => "below_size_threshold",
          "note" => "micro entity"
        }
      })
      |> render_submit()

      view |> element("#compliance-fw-nis2") |> render_click()
      assert has_element?(view, "#compliance-out-of-scope", "NIS2")
      assert has_element?(view, "#compliance-out-of-scope", "Below NIS2 size threshold")
      refute has_element?(view, "#compliance-row-asset_inventory")
      assert ComplianceScope.get()["nis2"].applicable == false
    end

    test "non-admin cannot change scope" do
      editor = AccountsFixtures.user_fixture(%{role: :editor})
      {:ok, view, _} = live(log_in_user(build_conn(), editor), ~p"/admin/compliance")

      refute has_element?(view, "#compliance-scope-nis2 button[type=submit]")

      render_hook(view, "save_scope", %{
        "scope" => %{"framework" => "nis2", "applicable" => "false", "basis" => "", "note" => ""}
      })

      assert ComplianceScope.get()["nis2"].applicable == nil
    end
  end

  describe "AdminLive.Compliance" do
    test "renders with unacknowledged drift events present", %{conn: conn} do
      domain = Ravner.DomainsFixtures.domain_fixture()

      {:ok, _} =
        Ravner.Domains.DriftDetector.record_new_subdomain(domain.id, "shadow.example.com")

      {:ok, view, _html} = live(conn, ~p"/admin/compliance")
      assert has_element?(view, "#compliance-row-drift_and_trends")
    end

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
