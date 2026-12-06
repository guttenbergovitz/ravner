defmodule RavnerWeb.AdminLive.DeliverySettingsTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures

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

      invalid_html = render_hook(view, "set_tab", %{"tab" => "nonexistent_delivery_tab_xyz"})
      assert invalid_html =~ "SMS Provider"
    end
  end
end
