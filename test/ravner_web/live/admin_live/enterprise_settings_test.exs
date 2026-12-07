defmodule RavnerWeb.AdminLive.EnterpriseSettingsTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.{AccountsFixtures, DeliverySettings}

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    %{conn: log_in_user(conn, admin), admin: admin}
  end

  test "saves encrypted OIDC SSO settings in /admin/settings/sso and shows SSO button on /users/log-in",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/admin/settings/sso")
    assert has_element?(view, "#admin-sidebar")
    assert has_element?(view, "#oidc-settings-form")

    view
    |> form("#oidc-settings-form", %{
      oidc: %{
        enabled: "true",
        provider_label: "Entra ID SSO",
        issuer_url: "https://login.microsoftonline.com/acme/v2.0",
        client_id: "client-abc",
        client_secret: "secret-xyz",
        allowed_domains: "acme.com",
        auto_provision: "true",
        default_role: "viewer"
      }
    })
    |> render_submit()

    assert DeliverySettings.oidc_status().ready?
    refute render(view) =~ "secret-xyz"

    login_conn = get(build_conn(), ~p"/users/log-in")
    assert html_response(login_conn, 200) =~ "Sign in with Entra ID SSO"
  end

  test "saves encrypted Jira and GitHub Issues settings in /admin/settings/ticketing", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/admin/settings/ticketing")
    assert has_element?(view, "#jira-settings-form")
    assert has_element?(view, "#github-issues-settings-form")

    view
    |> form("#jira-settings-form", %{
      jira: %{
        enabled: "true",
        base_url: "https://acme.atlassian.net",
        email: "bot@acme.com",
        project_key: "SEC",
        issue_type: "Task",
        api_token: "jira-secret-123"
      }
    })
    |> render_submit()

    assert DeliverySettings.issue_tracker_status().jira.ready?
    refute render(view) =~ "jira-secret-123"
  end
end
