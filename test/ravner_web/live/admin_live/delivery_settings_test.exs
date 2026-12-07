defmodule RavnerWeb.AdminLive.DeliverySettingsTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DeliverySettings

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, conn: log_in_user(conn, admin), admin: admin}
  end

  describe "/admin/settings/delivery LiveView" do
    test "switches valid tabs and ignores unknown tab values without crashing", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/admin/settings/delivery")
      assert html =~ "Email Provider"

      sms_html = render_hook(view, "set_tab", %{"tab" => "sms"})
      assert sms_html =~ "SMS Provider"

      chatops_html = render_hook(view, "set_tab", %{"tab" => "chatops"})
      assert chatops_html =~ "Slack"
      assert chatops_html =~ "Microsoft Teams"
      assert chatops_html =~ "Discord"
      assert chatops_html =~ "Telegram"

      invalid_html = render_hook(view, "set_tab", %{"tab" => "nonexistent_delivery_tab_xyz"})
      assert invalid_html =~ "Slack"
    end

    test "saves encrypted ChatOps secrets without leaking plaintext into HTML and supports clearing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/admin/settings/delivery")
      view |> element("#delivery-tab-chatops") |> render_click()

      assert has_element?(view, "#chatops-settings-panel")

      secret_url = "https://hooks.slack.com/services/T99/B88/SUPERSECRETVALUE"

      html =
        view
        |> form("#chatops-form-slack", %{
          "channel" => "slack",
          "enabled" => "true",
          "secret" => secret_url
        })
        |> render_submit()

      assert html =~ "Active"
      refute html =~ "SUPERSECRETVALUE"
      assert DeliverySettings.get("chatops_slack_webhook_url") == secret_url

      # Clearing removes the stored credential
      assert has_element?(view, "#chatops-clear-slack")
      cleared_html = view |> element("#chatops-clear-slack") |> render_click()
      assert cleared_html =~ "Not configured"
      assert DeliverySettings.get("chatops_slack_webhook_url") == nil
    end
  end
end
