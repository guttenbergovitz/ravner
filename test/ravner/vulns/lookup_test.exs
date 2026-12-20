defmodule Ravner.Vulns.LookupTest do
  use ExUnit.Case, async: true

  alias Ravner.Vulns.Lookup

  @query {"npm", "lodash", "4.17.20"}

  @vuln %{
    "id" => "GHSA-p6mc-m468-83gw",
    "aliases" => ["CVE-2021-23337"],
    "severity" => [
      %{"type" => "CVSS_V3", "score" => "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"}
    ],
    "affected" => [
      %{
        "package" => %{"ecosystem" => "npm", "name" => "lodash"},
        "ranges" => [%{"type" => "SEMVER", "events" => [%{"fixed" => "4.17.21"}]}]
      }
    ]
  }

  @nvd_cve %{
    "id" => "CVE-2021-23337",
    "descriptions" => [%{"lang" => "en", "value" => "Command injection in lodash"}],
    "metrics" => %{
      "cvssMetricV31" => [
        %{
          "cvssData" => %{
            "baseScore" => 7.2,
            "vectorString" => "CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:H/I:H/A:H",
            "baseSeverity" => "HIGH"
          }
        }
      ]
    }
  }

  defp osv_ok(vulns), do: fn _ -> {:ok, %{"results" => [%{"vulns" => vulns}]}} end
  defp nvd_ok, do: fn _url, _h -> {:ok, 200, %{"vulnerabilities" => [%{"cve" => @nvd_cve}]}} end
  defp ghsa_empty, do: fn _url, _h -> {:ok, 200, []} end

  test "OSV + NVD + GHSA merge into one finding with all sources and no notes" do
    {:ok, out, notes} =
      Lookup.run([@query],
        threat_enabled: false,
        osv: [post: osv_ok([@vuln])],
        nvd: [get: nvd_ok(), sleep: fn _ -> :ok end],
        ghsa: [get: ghsa_empty(), token: ""]
      )

    [f] = out[@query]
    assert Enum.sort(f.sources) == ["nvd", "osv"]
    assert f.score_source == "nvd"
    assert f.fixed_versions == ["4.17.21"]
    assert notes == ["exploitation data (KEV, EPSS) not checked"]
  end

  test "an OSV failure fails the whole run" do
    assert {:error, {:osv_unavailable, :timeout}} =
             Lookup.run([@query],
               threat_enabled: false,
               osv: [post: fn _ -> {:error, :timeout} end],
               ghsa_enabled: false,
               nvd_enabled: false
             )
  end

  test "NVD rate limit is reported with the CVEs not enriched" do
    get = fn _url, _h -> {:ok, 429, %{}} end

    {:ok, out, notes} =
      Lookup.run([@query],
        threat_enabled: false,
        osv: [post: osv_ok([@vuln])],
        nvd: [get: get, sleep: fn _ -> :ok end],
        ghsa: [get: ghsa_empty(), token: ""]
      )

    [f] = out[@query]
    assert f.sources == ["osv"]
    assert Enum.any?(notes, &(&1 =~ "NVD rate limited: not enriched: CVE-2021-23337"))
  end

  test "GHSA rate limit is reported, OSV results kept, run is partial" do
    {:partial, out, notes, 1} =
      Lookup.run([@query],
        threat_enabled: false,
        osv: [post: osv_ok([@vuln])],
        nvd_enabled: false,
        ghsa: [get: fn _, _ -> {:ok, 403, []} end, token: ""]
      )

    assert [%{sources: ["osv"]}] = out[@query]
    assert Enum.any?(notes, &(&1 =~ "GHSA rate limited"))
  end

  test "a clean run without GHSA failures is ok, not partial" do
    assert {:ok, _, _} =
             Lookup.run([@query],
               threat_enabled: false,
               osv: [post: osv_ok([@vuln])],
               nvd_enabled: false,
               ghsa: [get: ghsa_empty(), token: ""]
             )
  end

  test "OSV paging truncation is reported" do
    always_more = fn _ ->
      {:ok, %{"results" => [%{"vulns" => [@vuln], "next_page_token" => "more"}]}}
    end

    {:ok, _out, notes} =
      Lookup.run([@query],
        threat_enabled: false,
        osv: [post: always_more],
        nvd_enabled: false,
        ghsa_enabled: false
      )

    assert Enum.any?(notes, &(&1 =~ "OSV paging stopped"))
  end

  test "a query with no findings still appears with an empty list" do
    {:ok, out, _} =
      Lookup.run([@query],
        threat_enabled: false,
        osv: [post: osv_ok([])],
        nvd_enabled: false,
        ghsa: [get: ghsa_empty(), token: ""]
      )

    assert out[@query] == []
  end
end
