defmodule Ravner.SecurityScans.StartScanTest do
  use Ravner.DataCase, async: true

  import Ecto.Query

  alias Ravner.DomainsFixtures
  alias Ravner.Repo
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.SecurityScan

  defp attrs(domain_id, tool \\ "light_scan") do
    %{
      domain_id: domain_id,
      tool: tool,
      status: "running",
      target: "example.test",
      started_at: DateTime.utc_now()
    }
  end

  test "a second start for the same domain is refused while a scan is running" do
    domain = DomainsFixtures.domain_fixture()

    assert {:ok, _first} = SecurityScans.start_scan(attrs(domain.id))

    assert {:error, :already_running} =
             SecurityScans.start_scan(attrs(domain.id, "security_scan"))
  end

  test "a start is allowed again once the running scan has finished" do
    domain = DomainsFixtures.domain_fixture()
    {:ok, first} = SecurityScans.start_scan(attrs(domain.id))

    Repo.update_all(from(s in SecurityScan, where: s.id == ^first.id), set: [status: "completed"])

    assert {:ok, _second} = SecurityScans.start_scan(attrs(domain.id))
  end

  test "a stale running scan (watchdog window passed) does not block a start" do
    domain = DomainsFixtures.domain_fixture()
    {:ok, first} = SecurityScans.start_scan(attrs(domain.id))
    old = DateTime.add(DateTime.utc_now(), -30, :minute)
    Repo.update_all(from(s in SecurityScan, where: s.id == ^first.id), set: [inserted_at: old])

    assert {:ok, _second} = SecurityScans.start_scan(attrs(domain.id))
  end

  test "a start from outside the LiveView is announced on the domain topic" do
    domain = DomainsFixtures.domain_fixture()
    Phoenix.PubSub.subscribe(Ravner.PubSub, "security_scan:domain:#{domain.id}")

    {:ok, _scan} = SecurityScans.start_scan(attrs(domain.id))

    assert_received {:security_scan_changed, domain_id}
    assert domain_id == domain.id
  end
end
