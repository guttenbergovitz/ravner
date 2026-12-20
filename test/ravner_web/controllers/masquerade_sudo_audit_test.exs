defmodule RavnerWeb.MasqueradeSudoAuditTest do
  use RavnerWeb.ConnCase, async: false

  import Ecto.Query

  alias Ravner.AccountsFixtures
  alias Ravner.Accounts.MasqueradeSession
  alias Ravner.Repo

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin, name: "Super Admin"})
    viewer = AccountsFixtures.user_fixture(%{role: :viewer, name: "Regular Viewer"})
    {:ok, conn: log_in_user(conn, admin), admin: admin, viewer: viewer}
  end

  defp stale_login(conn, admin) do
    # Logged in an hour ago: outside the 10-minute sudo window.
    log_in_user(conn, admin,
      token_authenticated_at: DateTime.add(DateTime.utc_now(:second), -60, :minute)
    )
  end

  test "masquerade start needs a fresh sign-in", %{conn: conn, admin: admin, viewer: viewer} do
    conn = conn |> stale_login(admin) |> post(~p"/admin/masquerade/#{viewer.id}")

    assert redirected_to(conn) == ~p"/users/log-in"
    assert get_session(conn, :masquerading_admin_token) == nil
    assert Repo.aggregate(MasqueradeSession, :count) == 0
  end

  test "start and stop are recorded with admin, target and times", %{
    conn: conn,
    admin: admin,
    viewer: viewer
  } do
    conn = post(conn, ~p"/admin/masquerade/#{viewer.id}")
    assert redirected_to(conn) == ~p"/dashboard"

    [session] = Repo.all(from(s in MasqueradeSession))
    assert session.admin_user_id == admin.id
    assert session.target_user_id == viewer.id
    assert session.started_at != nil
    assert session.ended_at == nil

    conn = conn |> recycle() |> delete(~p"/admin/unmasquerade")
    assert redirected_to(conn) == ~p"/admin/users"

    closed = Repo.get!(MasqueradeSession, session.id)
    assert closed.ended_at != nil
  end
end
