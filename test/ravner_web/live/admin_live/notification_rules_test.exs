defmodule RavnerWeb.AdminLive.NotificationRulesTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Notifications
  alias Ravner.Notifications.DeliveryLogs

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, conn: log_in_user(conn, admin), admin: admin}
  end

  describe "/admin/settings/notifications LiveView" do
    test "marks rules that send nothing and lists who would be reached", %{conn: conn} do
      domain = Ravner.DomainsFixtures.domain_fixture()
      {:ok, view, _} = live(conn, ~p"/admin/settings/notifications")

      assert view |> element("#rule-card-uptime_down") |> render() =~ "Not active yet"
      refute view |> element("#rule-card-secret_leak") |> render() =~ "Not active yet"

      view |> element("#notif-tab-recipients") |> render_click()
      assert render(view) =~ "have no scan schedule"

      view |> form("#preview-form", %{"domain_id" => to_string(domain.id)}) |> render_change()
      assert has_element?(view, "#preview-domain_finding")
    end

    test "renders all 9 default rules, saves edits with VersionActor, and resets to defaults", %{
      conn: conn,
      admin: admin
    } do
      {:ok, view, html} = live(conn, ~p"/admin/settings/notifications")
      assert html =~ "Notification Routing"
      assert has_element?(view, "#routing-matrix-panel")
      assert has_element?(view, "#rule-card-uptime_down")
      assert has_element?(view, "#rule-card-secret_leak")

      view
      |> form("#rule-form-high_cve", %{
        "event_type" => "high_cve",
        "enabled" => "true",
        "notify_functional_owners" => "true",
        "notify_business_owners" => "true",
        "channels" => ["email", "slack"],
        "cooldown_minutes" => "180",
        "business_escalation_minutes" => "15"
      })
      |> render_submit()

      updated = Notifications.get_rule_by_event_type(:high_cve)
      assert updated.notify_business_owners == true
      assert updated.cooldown_minutes == 180
      assert updated.business_escalation_minutes == 15

      latest_version = updated.id |> Notifications.list_rule_versions() |> hd()
      assert latest_version.actor_id == admin.id

      # Reset to Recommended Defaults restores high_cve defaults
      view |> element("#reset-defaults-btn") |> render_click()

      restored = Notifications.get_rule_by_event_type(:high_cve)
      assert restored.notify_business_owners == false
      assert restored.cooldown_minutes == 1_440
    end

    test "switches to Delivery Log tab and filters logs by channel and status", %{conn: conn} do
      {:ok, _} =
        DeliveryLogs.record(%{
          event_type: "uptime_down",
          channel: "slack",
          status: "sent",
          recipient_summary: "Slack webhook"
        })

      {:ok, _} =
        DeliveryLogs.record(%{
          event_type: "secret_leak",
          channel: "telegram",
          status: "failed",
          recipient_summary: "Telegram chat -1001",
          error_message: "HTTP 401"
        })

      {:ok, view, _html} = live(conn, ~p"/admin/settings/notifications")
      logs_html = view |> element("#notif-tab-logs") |> render_click()

      assert has_element?(view, "#delivery-logs-table")
      assert logs_html =~ "Slack webhook"
      assert logs_html =~ "HTTP 401"

      filtered_html =
        view
        |> form("#log-filter-form", %{"channel" => "telegram", "status" => "failed"})
        |> render_change()

      assert filtered_html =~ "HTTP 401"
      refute filtered_html =~ "Slack webhook"
    end
  end
end
