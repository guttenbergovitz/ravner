defmodule Ravner.Vulns.ThreatCacheTest do
  use Ravner.DataCase, async: false

  alias Ravner.Repo
  alias Ravner.Vulns.{EpssEntry, ThreatCache, ThreatIntelEntry}

  @kev_feed %{
    "catalogVersion" => "2026.12.01",
    "dateReleased" => "2026-12-01",
    "vulnerabilities" => [
      %{"cveID" => "CVE-2026-1111", "dateAdded" => "2026-11-30", "vendorProject" => "Acme"}
    ]
  }

  # Counts downloads so the tests can tell a cache hit from a network call.
  defp kev_get(body, status \\ 200) do
    test_pid = self()

    fn url ->
      send(test_pid, {:kev_download, url})
      {:ok, status, body}
    end
  end

  defp epss_get(rows) do
    test_pid = self()

    fn url ->
      send(test_pid, {:epss_download, url})

      data =
        for {cve, epss} <- rows do
          %{
            "cve" => String.downcase(cve),
            "epss" => to_string(epss),
            "percentile" => "0.5",
            "date" => "2026-12-16"
          }
        end

      {:ok, 200, Jason.encode!(%{"data" => data})}
    end
  end

  test "KEV is downloaded once and then served from the database" do
    assert {:ok, cat} = ThreatCache.kev(get: kev_get(@kev_feed))
    assert Map.has_key?(cat.entries, "CVE-2026-1111")
    assert_received {:kev_download, _}

    assert {:ok, cached} = ThreatCache.kev(get: kev_get(@kev_feed))
    assert Map.has_key?(cached.entries, "CVE-2026-1111")
    refute_received {:kev_download, _}
  end

  test "a stale KEV catalogue is not used when the download fails" do
    Repo.insert!(%ThreatIntelEntry{
      source: "kev",
      payload: @kev_feed,
      fetched_at: DateTime.add(DateTime.utc_now(), -3 * 86_400, :second)
    })

    assert {:error, {:stale_catalogue, {:http, 503}}} = ThreatCache.kev(get: kev_get(nil, 503))
  end

  test "no cache and a failed download is an error, so the status stays unknown" do
    assert {:error, {:http, 500}} = ThreatCache.kev(get: kev_get(nil, 500))
  end

  test "EPSS queries only the CVEs without a fresh score" do
    first = ThreatCache.epss(["CVE-2026-2001"], get: epss_get([{"CVE-2026-2001", 0.4}]))
    assert first.scores["CVE-2026-2001"].epss == 0.4
    assert_received {:epss_download, _}

    second =
      ThreatCache.epss(["CVE-2026-2001", "CVE-2026-2002"],
        get: epss_get([{"CVE-2026-2002", 0.1}])
      )

    assert second.scores["CVE-2026-2001"].epss == 0.4
    assert second.scores["CVE-2026-2002"].epss == 0.1
    # Only CVE-2026-2002 was requested from the network.
    assert_received {:epss_download, url}
    assert url =~ "CVE-2026-2002"
    refute url =~ "CVE-2026-2001"
  end

  test "an EPSS score older than a day is asked again" do
    Repo.insert!(%EpssEntry{
      cve_id: "CVE-2026-3001",
      epss: 0.9,
      percentile: 0.9,
      score_date: "2026-01-01",
      fetched_at: DateTime.add(DateTime.utc_now(), -3 * 86_400, :second)
    })

    result = ThreatCache.epss(["CVE-2026-3001"], get: epss_get([{"CVE-2026-3001", 0.2}]))

    assert result.scores["CVE-2026-3001"].epss == 0.2
    assert_received {:epss_download, _}
  end
end
