defmodule RavnerWeb.AdminLive.DesignSystemTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, conn: log_in_user(conn, admin), admin: admin}
  end

  describe "/admin/design-system access control" do
    test "redirects non-admin users", %{conn: conn} do
      viewer = AccountsFixtures.user_fixture(%{role: :viewer})
      viewer_conn = log_in_user(conn, viewer)

      assert {:error, {:redirect, %{to: "/domains"}}} =
               live(viewer_conn, ~p"/admin/design-system")
    end
  end

  describe "/admin/design-system showcase" do
    test "renders Tokens tab and switches across Atoms, Molecules, and Organisms", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/admin/design-system")

      assert html =~ "Synergy Design System"
      assert has_element?(view, "#synergy-tab-tokens")

      view |> render_hook("set_tab", %{"tab" => "atoms"})
      assert has_element?(view, "#synergy-tab-atoms")

      view |> render_hook("set_tab", %{"tab" => "molecules"})
      assert has_element?(view, "#synergy-tab-molecules")

      view |> render_hook("set_tab", %{"tab" => "organisms"})
      assert has_element?(view, "#synergy-tab-organisms")

      # Invalid tab does not crash and preserves current tab
      view |> render_hook("set_tab", %{"tab" => "nonexistent_tab_xyz"})
      assert has_element?(view, "#synergy-tab-organisms")
    end

    test "opens and closes the interactive Synergy modal preview", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/admin/design-system")

      view |> render_hook("set_tab", %{"tab" => "organisms"})
      refute has_element?(view, "#synergy-demo-modal")

      view |> element("#btn-open-demo-modal") |> render_click()
      assert has_element?(view, "#synergy-demo-modal")

      view |> element("#btn-confirm-demo-modal") |> render_click()
      refute has_element?(view, "#synergy-demo-modal")
    end
  end
end
