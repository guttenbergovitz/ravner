defmodule Ravner.SecurityScansMergeTest do
  use Ravner.DataCase, async: false

  alias Ravner.DomainsFixtures
  alias Ravner.SecurityScans

  setup do
    domain =
      DomainsFixtures.domain_fixture(%{name: "merge-#{System.unique_integer([:positive])}.com"})

    {:ok, domain: domain}
  end

  defp completed_scan(domain, phases, findings) do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "security_scan",
        status: "completed",
        progress: 100,
        coverage: %{"mode" => "heavy", "phases" => phases}
      })

    for {source, cve} <- findings do
      {:ok, _} =
        SecurityScans.create_finding(%{
          security_scan_id: scan.id,
          severity: "high",
          title: "Finding #{cve}",
          target: domain.name,
          detail: %{"source" => source, "cve" => cve}
        })
    end

    scan
  end

  defp ok(extra \\ %{}), do: Map.merge(%{"status" => "ok"}, extra)

  test "a later scan that skipped or failed a phase keeps that phase's earlier results",
       %{domain: domain} do
    completed_scan(
      domain,
      %{"cve" => ok(), "tls_headers" => ok()},
      [{"osv.dev", "CVE-2024-AAAA"}, {"tls_audit", "TLS-1"}]
    )

    # Newer light scan: re-measured cve, skipped tls_headers.
    completed_scan(
      domain,
      %{"cve" => ok(), "tls_headers" => %{"status" => "skipped"}},
      [{"osv.dev", "CVE-2024-BBBB"}]
    )

    # Newest scan: tls_headers errored, cve measured with nothing found.
    completed_scan(
      domain,
      %{"cve" => ok(), "tls_headers" => %{"status" => "error", "reason" => "timeout"}},
      []
    )

    cves =
      domain.id |> SecurityScans.surface_findings_for_domain() |> Enum.map(& &1.detail["cve"])

    # cve: newest measured scan has nothing, so no CVE shows (its phase is measured as clean).
    refute "CVE-2024-AAAA" in cves
    refute "CVE-2024-BBBB" in cves
    # tls_headers: the earlier measured result survives the later skip and error.
    assert "TLS-1" in cves

    # Each measured check reports the scan it came from, not only the newest scan.
    sources = SecurityScans.phase_sources_for_domain(domain.id)
    assert Enum.map(sources, &elem(&1, 0)) == ["cve", "tls_headers"]
    assert Enum.map(sources, &elem(&1, 2)) == ["heavy", "heavy"]
  end

  test "an incomplete later run adds what it found and removes nothing", %{domain: domain} do
    completed_scan(domain, %{"curated_probes" => ok()}, [{"curated_probes", "OLD"}])

    completed_scan(domain, %{"curated_probes" => %{"status" => "partial"}}, [
      {"curated_probes", "OLD"},
      {"curated_probes", "NEW"}
    ])

    completed_scan(domain, %{"curated_probes" => %{"status" => "partial"}}, [
      {"curated_probes", "NEW"}
    ])

    cves =
      domain.id |> SecurityScans.surface_findings_for_domain() |> Enum.map(& &1.detail["cve"])

    assert Enum.sort(cves) == ["NEW", "OLD"]
  end

  test "a new finding of an incomplete run shows next to an older clean result",
       %{domain: domain} do
    completed_scan(domain, %{"curated_probes" => ok()}, [])

    completed_scan(domain, %{"curated_probes" => %{"status" => "partial"}}, [
      {"curated_probes", "EXPOSED"}
    ])

    assert [%{detail: %{"cve" => "EXPOSED"}}] =
             SecurityScans.surface_findings_for_domain(domain.id)
  end

  test "newest measured scan replaces the same phase from an older scan", %{domain: domain} do
    completed_scan(domain, %{"cve" => ok()}, [{"osv.dev", "CVE-2024-OLD"}])
    completed_scan(domain, %{"cve" => ok()}, [{"osv.dev", "CVE-2024-NEW"}])

    cves =
      domain.id |> SecurityScans.surface_findings_for_domain() |> Enum.map(& &1.detail["cve"])

    assert cves == ["CVE-2024-NEW"]
  end
end
