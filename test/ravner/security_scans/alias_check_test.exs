defmodule Ravner.SecurityScans.AliasCheckTest do
  use RavnerWeb.ConnCase, async: false

  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Ravner.{AccountsFixtures, DomainsFixtures, Repo, SecurityScans}
  alias Ravner.SecurityScans.{AliasCheck, SecurityScan}
  alias Ravner.Workers.AliasCheckDispatcher

  defmodule Dns do
    def cname("gone." <> _), do: Application.get_env(:ravner, :alias_test_answer)
    def cname("target.azurewebsites.net"), do: {:error, :nxdomain}
    def cname(_), do: {:ok, nil}
  end

  setup do
    previous = Application.get_env(:ravner, :alias_resolver)
    Application.put_env(:ravner, :alias_resolver, Dns)

    on_exit(fn ->
      Application.put_env(:ravner, :alias_resolver, previous)
      Application.delete_env(:ravner, :alias_test_answer)
    end)

    answer({:ok, "target.azurewebsites.net"})

    {:ok,
     gone: domain("gone.example.com", :decommissioned), fine: domain("fine.example.com", :active)}
  end

  defp answer(value), do: Application.put_env(:ravner, :alias_test_answer, value)

  defp domain(name, state),
    do: DomainsFixtures.domain_fixture(%{name: name, lifecycle_state: state})

  defp days_ago(domain, days) do
    at = NaiveDateTime.utc_now(:second) |> NaiveDateTime.add(-days, :day)

    Repo.update_all(from(s in SecurityScan, where: s.domain_id == ^domain.id),
      set: [inserted_at: at]
    )
  end

  test "checks only domains without security scans, weekly or daily while a problem is open",
       %{gone: gone, fine: fine} do
    parked = domain("parked.example.com", :placeholder)
    moved = domain("moved.example.com", :redirect_external)
    assert AliasCheck.due_domain_ids() == Enum.sort([gone.id, parked.id, moved.id])

    assert :ok = AliasCheckDispatcher.perform(%Oban.Job{args: %{}})
    assert AliasCheck.due_domain_ids() == [gone.id]
    assert SecurityScans.surface_findings_for_domain(fine.id) == []

    days_ago(parked, 8)
    assert AliasCheck.due_domain_ids() == Enum.sort([gone.id, parked.id])
  end

  test "keeps the problem when a lookup fails, closes it when fixed, reports its return",
       %{gone: gone} do
    {:ok, _} = AliasCheck.run(gone.id)
    assert [%{domain_name: "gone.example.com", severity: "high"}] = AliasCheck.open_problems()
    assert AliasCheck.open_problems(domain_ids: []) == []

    answer({:error, :timeout})
    assert {:error, _} = AliasCheck.run(gone.id)
    assert [_] = AliasCheck.open_problems()

    answer({:ok, nil})
    {:ok, _} = AliasCheck.run(gone.id)
    assert AliasCheck.open_problems() == []
    assert SecurityScans.surface_findings_for_domain(gone.id) == []

    answer({:ok, "target.azurewebsites.net"})
    {:ok, _} = AliasCheck.run(gone.id)
    assert [_] = AliasCheck.open_problems()
  end

  test "never counts as a security scan", %{gone: gone} do
    {:ok, _} = AliasCheck.run(gone.id)

    assert SecurityScans.latest_security_scan(gone.id) == nil
    assert SecurityScans.latest_surface_coverage(gone.id) == nil
    assert SecurityScans.scan_coverage_summary(gone.id) == nil

    # Back in use: the finding is part of the totals and leaves the separate list.
    Repo.update_all(from(d in "domains", where: d.id == ^gone.id),
      set: [lifecycle_state: "active"]
    )

    assert AliasCheck.open_problems() == []
    assert %{high: 1, scanned_domains_count: 0} = SecurityScans.portfolio_security_summary()
  end

  test "keeps an earlier security scan's other results", %{gone: gone} do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: gone.id,
        tool: "light_scan",
        status: "completed",
        coverage: %{"mode" => "light", "phases" => %{"mail" => %{"status" => "ok"}}}
      })

    {:ok, 1} =
      SecurityScans.create_findings_batch(scan.id, [
        %{severity: "low", title: "Old", target: "x", detail: %{"source" => "mail_audit"}}
      ])

    for _ <- 1..7, do: {:ok, _} = AliasCheck.run(gone.id)

    assert SecurityScans.latest_security_scan(gone.id).id == scan.id

    assert gone.id
           |> SecurityScans.surface_findings_for_domain()
           |> Enum.map(& &1.title)
           |> Enum.sort() ==
             ["Alias of a cloud address that nobody uses", "Old"]

    # Old checks do not pile up.
    assert Repo.aggregate(from(s in SecurityScan, where: s.tool == "alias_check"), :count) == 1
  end

  test "is shown on the domain page and the dashboard", %{conn: conn, gone: gone} do
    parked = domain("gone.parked.com", :placeholder)
    for d <- [gone, parked], do: {:ok, _} = AliasCheck.run(d.id)
    conn = log_in_user(conn, AccountsFixtures.user_fixture(%{role: :admin}))

    for d <- [gone, parked] do
      {:ok, view, _} = live(conn, "/domains/#{d.id}")
      assert has_element?(view, "#forgotten-alias", "#{d.name} → target.azurewebsites.net")
    end

    {:ok, view, _} = live(conn, "/dashboard")
    render_async(view)
    render_click(view, "select_tab", %{"tab" => "security"})
    assert has_element?(view, "#forgotten-aliases", "gone.example.com")
    assert has_element?(view, "#forgotten-aliases", "placeholder")
  end
end
