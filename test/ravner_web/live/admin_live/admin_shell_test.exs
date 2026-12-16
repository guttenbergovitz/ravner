defmodule RavnerWeb.AdminLive.AdminShellTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures

  test "contextual sidebar shows the section of the current page", %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    admin_conn = log_in_user(conn, admin)

    {:ok, view, html} = live(admin_conn, ~p"/admin/users")
    assert has_element?(view, "#admin-sidebar")
    assert html =~ "People &amp; access"
    assert html =~ "Users &amp; logins"
    refute has_element?(view, "#admin-sidebar", "Delivery channels")

    {:ok, view, html} = live(admin_conn, ~p"/admin/settings/delivery")
    assert has_element?(view, "#admin-sidebar")
    assert html =~ "Notifications &amp; delivery"
    assert html =~ "Routing rules &amp; logs"
    refute has_element?(view, "#admin-sidebar", "People &amp; access")
  end

  test "editor sees only links allowed for the editor role", %{conn: conn} do
    editor = AccountsFixtures.user_fixture(%{role: :editor})
    editor_conn = log_in_user(conn, editor)

    {:ok, view, html} = live(editor_conn, ~p"/admin/triage")
    assert has_element?(view, "#admin-sidebar")
    assert html =~ "Inventory"
    assert html =~ "Asset triage"
    refute html =~ "Backup &amp; restore"
  end
end
