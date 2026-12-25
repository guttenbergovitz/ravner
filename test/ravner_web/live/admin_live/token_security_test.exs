defmodule RavnerWeb.AdminLive.TokenSecurityTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Crypto.TokenStore
  alias Ravner.Integrations.VcsIntegration
  alias Ravner.Repo

  @env "RAVNER_ENCRYPTION_KEY"

  setup %{conn: conn} do
    previous = System.get_env(@env)
    System.delete_env(@env)

    on_exit(fn ->
      if previous, do: System.put_env(@env, previous), else: System.delete_env(@env)
    end)

    integration =
      Repo.insert!(%VcsIntegration{
        name: "GitHub main",
        provider: "github",
        workspace: "acme",
        token: "ghp_plaintext_value",
        active: true
      })

    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, conn: log_in_user(conn, admin), integration: integration}
  end

  defp set_key, do: System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))

  defp row(view, integration),
    do: view |> element("#stored-token-#{integration.id}") |> render()

  test "without a key it warns and recommends one, with no encrypt button", ctx do
    {:ok, view, html} = live(ctx.conn, ~p"/admin/settings")

    assert row(view, ctx.integration) =~ "Stored in plain text"
    assert html =~ "RAVNER_ENCRYPTION_KEY"
    assert html =~ "recommended"
    refute has_element?(view, "#encrypt-token-#{ctx.integration.id}")
    refute html =~ "ghp_plaintext_value"
  end

  test "with a key it reminds and encrypts on request", ctx do
    set_key()
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/settings")

    assert row(view, ctx.integration) =~ "Stored in plain text"
    html = view |> element("#encrypt-token-#{ctx.integration.id}") |> render_click()

    assert html =~ "Token encrypted"
    assert row(view, ctx.integration) =~ "Encrypted"
    assert is_nil(Repo.get!(VcsIntegration, ctx.integration.id).token)
  end

  test "a new token can be pasted in, with a link to create one", ctx do
    set_key()
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/settings")

    assert row(view, ctx.integration) =~ "https://github.com/settings/tokens"

    view
    |> form("#replace-token-#{ctx.integration.id}", %{"token" => "ghp_rotated"})
    |> render_submit()

    reloaded = Repo.get!(VcsIntegration, ctx.integration.id)
    assert is_nil(reloaded.token)
    assert TokenStore.read(reloaded) == "ghp_rotated"
  end

  test "system status points to the settings page instead of a mix task", ctx do
    set_key()
    {:ok, _view, html} = live(ctx.conn, ~p"/admin/settings/system")

    assert html =~ "stored in plain text"
    assert html =~ ~s(href="/admin/settings")
    refute html =~ "mix ravner.crypto.backfill"
  end
end
