defmodule RavnerWeb.AdminLive.SystemStatusEncryptionTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Integrations.VcsIntegration
  alias Ravner.Repo

  @env "RAVNER_ENCRYPTION_KEY"

  setup do
    previous = System.get_env(@env)
    System.delete_env(@env)

    on_exit(fn ->
      if previous, do: System.put_env(@env, previous), else: System.delete_env(@env)
    end)

    :ok
  end

  test "the system status page shows the encryption state to an admin", %{conn: conn} do
    Repo.insert!(%VcsIntegration{
      name: "page-#{System.unique_integer([:positive])}",
      provider: "gitlab",
      workspace: "ws-#{System.unique_integer([:positive])}",
      token_type: "workspace",
      token: "t",
      active: true
    })

    admin = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, _view, html} = live(log_in_user(conn, admin), ~p"/admin/settings/system")

    assert html =~ "Token encryption"
    assert html =~ "RAVNER_ENCRYPTION_KEY"
  end
end
