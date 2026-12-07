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
      assert has_element?(view, "#synergy-tab-tokens", "text-4xs (token)")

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

    test "filter bar pushes one event with every control value and resets", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/admin/design-system")
      view |> render_hook("set_tab", %{"tab" => "molecules"})

      assert has_element?(view, "#synergy-demo-filter-bar-form")
      assert has_element?(view, "#synergy-demo-filter-count", "5 of 5 rows match")
      # Nothing to reset yet
      refute has_element?(view, "#synergy-demo-filter-bar-reset")

      # Search input change carries the whole form (query + selects)
      view
      |> element("#synergy-demo-filter-bar-form")
      |> render_change(%{"query" => "docs", "lifecycle" => "all", "tone" => "all"})

      assert has_element?(view, "#synergy-demo-filter-count", "1 of 5 rows match")
      assert has_element?(view, "#synergy-demo-filter-results", "docs.ravner.io")
      refute has_element?(view, "#synergy-demo-filter-results", "legacy.ravner.io")
      assert has_element?(view, "#synergy-demo-filter-bar-reset")

      # Select-only change filters on the select value
      view
      |> element("#synergy-demo-filter-bar-form")
      |> render_change(%{"query" => "", "lifecycle" => "priority", "tone" => "all"})

      assert has_element?(view, "#synergy-demo-filter-count", "2 of 5 rows match")
      assert has_element?(view, "#synergy-demo-filter-results", "api.ravner.io")
      refute has_element?(view, "#synergy-demo-filter-results", "legacy.ravner.io")

      # Reset button restores the defaults and disappears
      view |> element("#synergy-demo-filter-bar-reset") |> render_click()
      assert has_element?(view, "#synergy-demo-filter-count", "5 of 5 rows match")
      refute has_element?(view, "#synergy-demo-filter-bar-reset")

      # :actions slot buttons push their own events
      view |> element("#btn-toggle-demo-findings") |> render_click()
      assert has_element?(view, "#synergy-demo-filter-count", "3 of 5 rows match")
    end

    test "compact filter bar searches on every change and clears through the reset event", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/design-system")
      view |> render_hook("set_tab", %{"tab" => "molecules"})

      assert has_element?(view, "#synergy-demo-compact-filter-form")
      assert has_element?(view, "#synergy-demo-compact-count", "5 of 5 rows match")
      refute has_element?(view, "#synergy-demo-compact-filter-reset")

      view
      |> element("#synergy-demo-compact-filter-form")
      |> render_change(%{"query" => "docs"})

      assert has_element?(view, "#synergy-demo-compact-count", "1 of 5 rows match")
      assert has_element?(view, "#synergy-demo-compact-filter-reset", "Clear")

      # The reset button is part of the same form contract: it pushes on_reset with an empty query
      view |> element("#synergy-demo-compact-filter-reset") |> render_click()

      assert has_element?(view, "#synergy-demo-compact-count", "5 of 5 rows match")
      assert has_element?(view, "#synergy-demo-filter-count", "5 of 5 rows match")
      refute has_element?(view, "#synergy-demo-compact-filter-reset")
    end
  end
end
