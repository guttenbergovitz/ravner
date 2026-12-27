defmodule RavnerWeb.UptimeLive.AcknowledgeTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Domains
  alias Ravner.Repo
  alias Ravner.Uptime.DowntimeWindow

  test "operator can acknowledge an ongoing downtime incident in UptimeLive.Show", %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, domain} =
      Domains.create_domain(
        %{name: "uptime-ack-#{System.unique_integer([:positive])}.example.test"},
        actor: admin
      )

    window =
      %DowntimeWindow{
        domain_id: domain.id,
        started_at: DateTime.add(DateTime.utc_now(:second), -600, :second),
        failure_threshold_used: 2
      }
      |> Repo.insert!()

    conn = log_in_user(conn, admin)
    {:ok, view, _html} = live(conn, ~p"/uptime/#{domain.id}")

    assert has_element?(view, "#ack-window-#{window.id}")

    assert view |> element("#owner-alert") |> render() =~ "is off"

    html = view |> element("#ack-window-#{window.id}") |> render_click()

    refute has_element?(view, "#ack-window-#{window.id}")
    assert has_element?(view, "#ack-badge-#{window.id}")
    assert html =~ admin.email
    assert html =~ "business escalation paused"
  end
end
