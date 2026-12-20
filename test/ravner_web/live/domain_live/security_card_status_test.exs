defmodule RavnerWeb.DomainLive.SecurityCardStatusTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Repo
  alias Ravner.SecurityScans.SecurityScan

  defp insert_scan(domain, attrs) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    naive_now = DateTime.to_naive(now)

    Repo.insert!(
      struct(
        SecurityScan,
        Map.merge(
          %{
            domain_id: domain.id,
            tool: "light_scan",
            status: "completed",
            target: domain.name,
            started_at: now,
            completed_at: now,
            inserted_at: naive_now
          },
          attrs
        )
      )
    )
  end

  defp admin_conn(conn) do
    log_in_user(conn, AccountsFixtures.user_fixture(%{role: :admin}))
  end

  # The card reads the latest completed scan's reliability and shows a newer failed scan.
  test "a complete scan with no findings shows the green clean state", %{conn: conn} do
    domain = DomainsFixtures.domain_fixture()

    insert_scan(domain, %{
      reliability: "complete",
      coverage: %{"mode" => "light", "phases" => %{}}
    })

    {:ok, view, html} = live(admin_conn(conn), ~p"/domains/#{domain.id}")

    assert html =~ "No vulnerabilities or exposures detected"
    refute has_element?(view, "#newer-scan-failed")
  end

  test "partial coverage is not shown as green Completed or as clean", %{conn: conn} do
    domain = DomainsFixtures.domain_fixture()

    insert_scan(domain, %{reliability: "partial", coverage: %{"mode" => "light", "phases" => %{}}})

    {:ok, _view, html} = live(admin_conn(conn), ~p"/domains/#{domain.id}")

    assert html =~ "Partial coverage"
    refute html =~ "No vulnerabilities or exposures detected"
    assert html =~ "Not verified clean"
  end

  test "a failed scan newer than the completed one is shown with the date of the results", %{
    conn: conn
  } do
    domain = DomainsFixtures.domain_fixture()
    older = DateTime.utc_now() |> DateTime.add(-3600, :second) |> DateTime.truncate(:second)
    newer = DateTime.utc_now() |> DateTime.truncate(:second)
    older_naive = DateTime.to_naive(older)
    newer_naive = DateTime.to_naive(newer)

    insert_scan(domain, %{reliability: "complete", inserted_at: older_naive, completed_at: older})

    insert_scan(domain, %{
      status: "failed",
      error_message: "boom",
      inserted_at: newer_naive,
      completed_at: newer
    })

    {:ok, view, _html} = live(admin_conn(conn), ~p"/domains/#{domain.id}")

    assert has_element?(view, "#newer-scan-failed")
  end

  test "a failed scan older than the completed one is not flagged", %{conn: conn} do
    domain = DomainsFixtures.domain_fixture()
    older = DateTime.utc_now() |> DateTime.add(-3600, :second) |> DateTime.truncate(:second)
    newer = DateTime.utc_now() |> DateTime.truncate(:second)
    older_naive = DateTime.to_naive(older)
    newer_naive = DateTime.to_naive(newer)

    insert_scan(domain, %{
      status: "failed",
      error_message: "boom",
      inserted_at: older_naive,
      completed_at: older
    })

    insert_scan(domain, %{
      reliability: "complete",
      inserted_at: newer_naive,
      completed_at: newer
    })

    {:ok, view, _html} = live(admin_conn(conn), ~p"/domains/#{domain.id}")

    refute has_element?(view, "#newer-scan-failed")
  end
end
