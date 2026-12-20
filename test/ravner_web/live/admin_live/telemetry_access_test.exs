defmodule RavnerWeb.AdminLive.TelemetryAccessTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures

  test "editors cannot open telemetry", %{conn: conn} do
    editor = AccountsFixtures.user_fixture(%{role: :editor})
    conn = log_in_user(conn, editor)

    assert {:error, {:redirect, _}} = live(conn, ~p"/admin/telemetry")
  end

  test "admins can open telemetry", %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    conn = log_in_user(conn, admin)

    assert {:ok, _view, _html} = live(conn, ~p"/admin/telemetry")
  end
end
