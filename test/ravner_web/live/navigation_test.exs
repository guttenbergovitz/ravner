defmodule RavnerWeb.NavigationTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ravner.AccountsFixtures

  setup %{conn: conn} do
    admin = user_fixture(%{role: :admin})
    %{conn: log_in_user(conn, admin), admin: admin}
  end

  describe "LiveView top navigation bar (ADR 0011 P1)" do
    test "uses navigate= for LiveView links and keeps href= for controller links", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/dashboard")
      _ = render_async(view, 5_000)

      assert has_element?(view, "#app-header")
      assert has_element?(view, "#nav-dashboard[data-phx-link='redirect']")
      assert has_element?(view, "#nav-domains[data-phx-link='redirect']")
      assert has_element?(view, "#nav-ownership[data-phx-link='redirect']")
      assert has_element?(view, "#nav-uptime[data-phx-link='redirect']")

      # Controller and external endpoints stay standard links without data-phx-link
      assert has_element?(view, "a[href='/users/settings']:not([data-phx-link])")
      assert has_element?(view, "a[href='/users/log-out']:not([data-phx-link])")
      assert has_element?(view, "a[href='/api/swagger-ui']:not([data-phx-link])")
    end

    test "updates active highlight across live navigations within :authenticated", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/dashboard")
      _ = render_async(view, 5_000)
      assert has_element?(view, "#nav-dashboard.font-normal")
      refute has_element?(view, "#nav-uptime.font-normal")

      {:ok, uptime_view, _html} =
        view
        |> element("#nav-uptime")
        |> render_click()
        |> follow_redirect(conn, ~p"/uptime")

      assert has_element?(uptime_view, "#nav-uptime.font-normal")
      refute has_element?(uptime_view, "#nav-dashboard.font-normal")

      {:ok, domains_view, _html} =
        uptime_view
        |> element("#nav-domains")
        |> render_click()
        |> follow_redirect(conn, ~p"/domains")

      assert has_element?(domains_view, "#inventory-dropdown button.font-normal")
      refute has_element?(domains_view, "#nav-uptime.font-normal")
    end
  end
end
