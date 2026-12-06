defmodule RavnerWeb.DomainExportControllerTest do
  use RavnerWeb.ConnCase, async: false

  alias Ravner.AccountsFixtures

  setup %{conn: conn} do
    user = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, conn: log_in_user(conn, user), user: user}
  end

  describe "GET /domains/export" do
    test "returns CSV when lifecycle param is valid", %{conn: conn} do
      conn = get(conn, ~p"/domains/export?lifecycle=active")

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> List.first() =~ "text/csv"
    end

    test "returns CSV without crashing when lifecycle param is unknown", %{conn: conn} do
      conn = get(conn, ~p"/domains/export?lifecycle=nonexistent_lifecycle_atom_xyz")

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> List.first() =~ "text/csv"
    end
  end
end
