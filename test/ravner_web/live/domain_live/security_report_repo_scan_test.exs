defmodule RavnerWeb.DomainLive.SecurityReportRepoScanTest do
  @moduledoc """
  The repository scan runs off the LiveView process. The page must stay responsive and
  a second click must not start a second scan while one is running.

  Not async: the scan function is swapped through application env.
  """
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures

  setup %{conn: conn} do
    domain = DomainsFixtures.domain_fixture()
    user = AccountsFixtures.user_fixture(%{role: :admin})
    test_pid = self()

    # The fake scan reports its own pid, then waits until the test releases it.
    Application.put_env(:ravner, :domain_repo_scan_fun, fn _domain_id ->
      send(test_pid, {:scan_started, self()})

      receive do
        :release -> {:ok, []}
      end
    end)

    on_exit(fn -> Application.delete_env(:ravner, :domain_repo_scan_fun) end)

    {:ok, conn: log_in_user(conn, user), domain: domain}
  end

  test "button is disabled while a repo scan runs and a second click starts no scan", %{
    conn: conn,
    domain: domain
  } do
    {:ok, view, _html} = live(conn, ~p"/domains/#{domain.id}/security")

    view |> element("#run-repo-scan-btn") |> render_click()
    assert_receive {:scan_started, scan_pid}

    assert has_element?(view, "#run-repo-scan-btn[disabled]")

    # The LiveView still answers while the scan is running.
    assert render(view) =~ "Security"

    # The disabled button cannot be clicked. A forged event must still not start a second scan.
    render_hook(view, "run_repo_scan", %{})
    refute_receive {:scan_started, _}, 100

    send(scan_pid, :release)
    render_async(view)

    refute has_element?(view, "#run-repo-scan-btn[disabled]")
    assert render(view) =~ "No repository was scanned"
  end

  test "report refreshes when a scan of its domain finishes elsewhere", %{
    conn: conn,
    domain: domain
  } do
    {:ok, view, html} = live(conn, ~p"/domains/#{domain.id}/security")
    refute html =~ "External scan finding"

    {:ok, scan} =
      Ravner.SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name,
        summary: "1 finding detected"
      })

    {:ok, _} =
      Ravner.SecurityScans.create_finding(%{
        security_scan_id: scan.id,
        severity: "critical",
        title: "External scan finding",
        target: "https://#{domain.name}/.env",
        detail: %{"source" => "curated_probes", "category" => "secrets", "description" => "x"}
      })

    # Another process (admin, cron, VCS panel) announces the change; no reload by the user.
    Ravner.SecurityScans.broadcast_scan_changed(domain.id)

    assert render(view) =~ "External scan finding"
  end
end
