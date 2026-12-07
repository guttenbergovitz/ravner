defmodule RavnerWeb.AdminLive.AdminShellTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures

  test "renders 4-section Admin sidebar across core admin pages and restricts editor links", %{
    conn: conn
  } do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    admin_conn = log_in_user(conn, admin)

    for path <- [
          ~p"/admin/users",
          ~p"/admin/settings/delivery",
          ~p"/admin/settings/notifications"
        ] do
      {:ok, view, html} = live(admin_conn, path)
      assert has_element?(view, "#admin-sidebar")
      assert html =~ "People &amp; Access"
      assert html =~ "Notifications &amp; Delivery"
      assert html =~ "Integrations &amp; Keys"
      assert html =~ "Operations &amp; System"
    end

    # Editor on /admin/triage sees editor-accessible sidebar sections without admin-only groups
    editor = AccountsFixtures.user_fixture(%{role: :editor})
    editor_conn = log_in_user(build_conn(), editor)
    {:ok, view, html} = live(editor_conn, ~p"/admin/triage")
    assert has_element?(view, "#admin-sidebar")
    assert html =~ "People Directory"
    assert html =~ "Asset Triage"
    refute html =~ "Backup &amp; Restore"
  end
end
