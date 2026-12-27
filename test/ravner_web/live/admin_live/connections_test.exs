defmodule RavnerWeb.AdminLive.ConnectionsTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Swoosh.TestAssertions

  alias Ravner.{AccountsFixtures, DeliverySettings}
  alias Ravner.Integrations.{Connections, VCS}

  @list "/admin/settings/connections"

  setup %{conn: conn} do
    {:ok, conn: log_in_user(conn, AccountsFixtures.user_fixture(%{role: :admin}))}
  end

  # Every request goes to `fun`, none leaves the machine.
  defp stub(key, fun) do
    Application.put_env(:ravner, key, plug: fun, retry: false)
    on_exit(fn -> Application.delete_env(:ravner, key) end)
  end

  defp open(conn, id), do: conn |> live("#{@list}/#{id}") |> elem(1)

  defp submit(view, action, values, extra \\ %{}) do
    view
    |> element("#connection-form")
    |> render_submit(Map.merge(%{"do" => action, "values" => values}, extra))
  end

  test "Jira: details, a failed test, a working test, save", %{conn: conn} do
    test = self()

    stub(:issue_tracker_req_options, fn conn ->
      send(test, {:jira, conn.request_path, Plug.Conn.get_req_header(conn, "authorization")})

      if Plug.Conn.get_req_header(conn, "authorization") ==
           ["Basic " <> Base.encode64("a@example.com:good-token")],
         do: Req.Test.json(conn, %{"name" => "Security"}),
         else: Plug.Conn.send_resp(conn, 401, "")
    end)

    values = %{
      "base_url" => "https://acme.atlassian.net/",
      "email" => "a@example.com",
      "api_token" => "bad-token-value",
      "project_key" => "SEC"
    }

    view = open(conn, "jira")
    assert submit(view, "next", %{values | "api_token" => ""}) =~ "API token is missing."
    assert submit(view, "next", %{values | "base_url" => "http://x"}) =~ "must start with https"

    submit(view, "next", values)
    assert has_element?(view, "[aria-current=step]", "Test")
    submit(view, "test", values)
    html = render_async(view)
    assert html =~ "refused the credentials"
    refute html =~ "bad-token-value"
    refute :sys.get_state(view.pid) |> inspect(limit: :infinity) =~ "bad-token-value"
    refute DeliverySettings.configured?("jira_api_token")

    good = %{values | "api_token" => "good-token"}
    submit(view, "test", good)
    assert render_async(view) =~ "The account can see the project Security."
    assert_received {:jira, "/rest/api/3/project/SEC", _}

    submit(view, "save", good)
    assert_redirect(view, @list)

    assert %{jira: %{ready?: true, base_url: "https://acme.atlassian.net", issue_type: "Task"}} =
             DeliverySettings.issue_tracker_status()

    {:ok, list, html} = live(conn, @list)
    assert has_element?(list, "#connection-jira", "Works, tested")
    refute html =~ "good-token"
  end

  test "a saved token is kept, but not sent to a new address", %{conn: conn} do
    jira = Connections.get("jira")

    values = %{
      "base_url" => "https://acme.atlassian.net",
      "email" => "a@example.com",
      "api_token" => "tok",
      "project_key" => "SEC"
    }

    :ok = Connections.save(jira, values, {:ok, ""})

    view = open(conn, "jira")
    assert has_element?(view, "#connection-base_url[value='https://acme.atlassian.net']")
    assert has_element?(view, "#connection-api_token[placeholder^='Saved']")
    refute has_element?(view, "#connection-api_token[value]")

    empty = %{values | "api_token" => ""}
    moved = submit(view, "test", %{empty | "base_url" => "https://evil.example.com"})
    assert moved =~ "enter it again, because the address changed"

    submit(view, "save", %{empty | "project_key" => "OPS"})
    assert DeliverySettings.get("jira_api_token") == "tok"
    assert DeliverySettings.get("jira_project_key") == "OPS"

    {:ok, list, _} = live(conn, @list)
    assert has_element?(list, "#connection-jira", "Connected, not tested")
    list |> element("#connection-disconnect-jira") |> render_click()
    assert has_element?(list, "#connection-jira", "Not connected")
    refute DeliverySettings.configured?("jira_api_token")
    refute DeliverySettings.issue_tracker_status().jira.ready?
  end

  test "e-mail: the test uses the details on the form before they are saved", %{conn: conn} do
    values = %{"from_address" => "ops@acme.test", "from_name" => "Ops", "smtp_host" => "mx.test"}
    view = open(conn, "smtp")
    submit(view, "next", values)
    assert submit(view, "test", values, %{"to" => ""}) =~ "Enter where to send"

    submit(view, "test", values, %{"to" => "me@acme.test"})
    assert render_async(view) =~ "me@acme.test was accepted"
    assert_email_sent(from: {"Ops", "ops@acme.test"}, to: "me@acme.test")
    refute DeliverySettings.configured?("email_smtp_host")

    submit(view, "save", values)
    assert DeliverySettings.current_email_provider() == "smtp"
    assert DeliverySettings.get("email_smtp_host") == "mx.test"
  end

  test "Teams and SMS reach the services that send alerts", %{conn: conn} do
    stub(:webhook_req_options, &Plug.Conn.send_resp(&1, 202, ""))
    Application.put_env(:ravner, :webhook_host_resolver, fn _ -> {:error, :nxdomain} end)
    on_exit(fn -> Application.delete_env(:ravner, :webhook_host_resolver) end)

    teams = %{"secret" => "https://acme.example.com/hook"}
    view = open(conn, "teams")
    submit(view, "test", teams)
    assert render_async(view) =~ "The message was accepted"
    submit(view, "save", teams)
    assert DeliverySettings.chatops_channel_enabled?("teams")

    sms = %{
      "twilio_account_sid" => "AC1",
      "twilio_auth_token" => "t",
      "twilio_from_number" => "+48100"
    }

    submit(open(conn, "twilio"), "save", sms)
    assert Ravner.Uptime.SmsAdapter.adapter() == Ravner.Uptime.SmsAdapters.Twilio
  end

  test "GitHub: test, save, test again from the list and replace the token", %{conn: conn} do
    stub(:vcs_req_options, fn conn ->
      case Plug.Conn.get_req_header(conn, "authorization") do
        ["Bearer good" <> _] -> Req.Test.json(conn, %{"login" => "acme"})
        _ -> Plug.Conn.send_resp(conn, 401, "")
      end
    end)

    values = %{"workspace" => "acme", "token" => "good-1"}
    view = open(conn, "github")
    submit(view, "test", values)
    assert render_async(view) =~ "The token can read acme."
    submit(view, "save", values)

    {:ok, list, _} = live(conn, @list)
    list |> element("#connection-test-github") |> render_click()
    assert render_async(list) =~ "The token can read acme."

    view = open(conn, "github")
    assert has_element?(view, "#connection-workspace[value=acme]")
    assert submit(view, "save", %{values | "token" => ""}) =~ "Token is missing."
    submit(view, "save", %{values | "token" => "good-2"})
    assert [%{provider: "github"}] = VCS.list_integrations()
    assert VCS.resolve_credentials("github").token == "good-2"
  end

  test "every service opens and only administrators get in", %{conn: conn} do
    editor = AccountsFixtures.user_fixture(%{role: :editor})
    assert {:error, {:redirect, _}} = build_conn() |> log_in_user(editor) |> live(@list)

    assert {:error, {:redirect, _}} =
             build_conn() |> log_in_user(editor) |> live("#{@list}/jira")

    {:ok, list, _} = live(conn, @list)

    for {_, _, services} <- Connections.groups(), service <- services do
      assert has_element?(list, "#connection-#{service.id}")
      assert has_element?(open(conn, service.id), "#connection-form")
    end

    assert {:error, {:live_redirect, %{to: @list}}} = live(conn, "#{@list}/unknown")
  end
end
