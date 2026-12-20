defmodule RavnerWeb.DomainLive.SecurityReportScanStateTest do
  @moduledoc """
  The report must not present an empty findings list as clean unless the latest
  completed scan is complete.
  """
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.SecurityScans

  @complete %{
    "mode" => "light",
    "phases" => %{
      "http_probe" => %{"status" => "ok"},
      "curated_probes" => %{"status" => "ok"},
      "cve" => %{"status" => "ok"},
      "tls_headers" => %{"status" => "ok"},
      "port_probe" => %{"status" => "ok"}
    }
  }

  setup %{conn: conn} do
    domain = DomainsFixtures.domain_fixture()
    user = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, conn: log_in_user(conn, user), domain: domain}
  end

  test "a domain never scanned is not shown as clean", %{conn: conn, domain: domain} do
    {:ok, _view, html} = live(conn, ~p"/domains/#{domain.id}/security")

    assert html =~ "Not scanned yet"
    refute html =~ "No security issues detected"
  end

  test "a failed latest scan is shown as failed, with its error", %{conn: conn, domain: domain} do
    {:ok, _} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "security_scan",
        status: "failed",
        target: domain.name,
        error_message: "DNS resolution timed out"
      })

    {:ok, _view, html} = live(conn, ~p"/domains/#{domain.id}/security")

    assert html =~ "Latest scan failed"
    assert html =~ "DNS resolution timed out"
    refute html =~ "No security issues detected"
  end

  test "a complete scan with no findings is shown as clean", %{conn: conn, domain: domain} do
    {:ok, _} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "security_scan",
        status: "completed",
        target: domain.name,
        coverage: @complete
      })

    {:ok, view, html} = live(conn, ~p"/domains/#{domain.id}/security")

    refute has_element?(view, "[data-scan-state]")
    assert html =~ "No security issues detected"
  end
end
