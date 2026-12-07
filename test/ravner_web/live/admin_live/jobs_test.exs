defmodule RavnerWeb.AdminLive.JobsTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, conn: log_in_user(conn, admin), admin: admin}
  end

  describe "/admin/jobs LiveView" do
    test "switches valid tabs and ignores unknown tab values without crashing", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/admin/jobs")
      assert html =~ "Recent Jobs"

      schedules_html = render_hook(view, "set_tab", %{"tab" => "schedules"})
      assert schedules_html =~ "Active Schedules"

      invalid_html = render_hook(view, "set_tab", %{"tab" => "nonexistent_jobs_tab_xyz"})
      assert invalid_html =~ "Active Schedules"
      refute invalid_html =~ "Recent Jobs"
    end
  end
end
