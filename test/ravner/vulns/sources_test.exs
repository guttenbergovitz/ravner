defmodule Ravner.Vulns.SourcesTest do
  # Response shapes follow the published OSV, NVD 2.0 and GitHub advisory schemas.
  # The HTTP layer is replaced by fakes; no network is used.
  use ExUnit.Case, async: true

  alias Ravner.Vulns.{Finding, Ghsa, Nvd, Osv}

  @query {"npm", "lodash", "4.17.20"}

  @osv_vuln %{
    "id" => "GHSA-p6mc-m468-83gw",
    "aliases" => ["CVE-2021-23337"],
    "summary" => "Command injection in lodash",
    "severity" => [
      %{"type" => "CVSS_V3", "score" => "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"}
    ],
    "affected" => [
      %{
        "package" => %{"ecosystem" => "npm", "name" => "lodash"},
        "ranges" => [
          %{"type" => "SEMVER", "events" => [%{"introduced" => "0"}, %{"fixed" => "4.17.21"}]}
        ]
      },
      %{
        "package" => %{"ecosystem" => "npm", "name" => "other"},
        "ranges" => [%{"type" => "SEMVER", "events" => [%{"fixed" => "9.9.9"}]}]
      }
    ],
    "references" => [
      %{"type" => "ADVISORY", "url" => "https://github.com/advisories/GHSA-p6mc-m468-83gw"}
    ]
  }

  describe "OSV" do
    test "request body maps our ecosystem names to OSV names" do
      body_seen = self()

      post = fn body ->
        send(body_seen, {:body, body})
        {:ok, %{"results" => [%{"vulns" => []}, %{"vulns" => []}]}}
      end

      {:ok, _, []} =
        Osv.fetch([{"npm", "lodash", "4.17.20"}, {"pypi", "Flask", "2.0.1"}], post: post)

      assert_received {:body, %{queries: [q1, q2]}}

      assert q1 == %{
               "package" => %{"name" => "lodash", "ecosystem" => "npm"},
               "version" => "4.17.20"
             }

      assert q2["package"]["ecosystem"] == "PyPI"
    end

    test "parses a vuln: CVSS computed from vector, CVE alias, fixed version for this package only" do
      post = fn _ -> {:ok, %{"results" => [%{"vulns" => [@osv_vuln]}]}} end

      {:ok, found, []} = Osv.fetch([@query], post: post)
      [f] = found[@query]

      assert f.cve == "CVE-2021-23337"
      assert f.id == "GHSA-p6mc-m468-83gw"
      assert f.cvss_score == 9.8
      assert f.score_source == "osv"
      assert f.severity == "critical"
      assert f.fixed_versions == ["4.17.21"]
      assert f.sources == ["osv"]
      assert f.summary == "Command injection in lodash"
    end

    test "a query with no vulns maps to an empty list" do
      post = fn _ -> {:ok, %{"results" => [%{}]}} end
      assert {:ok, %{@query => []}, []} = Osv.fetch([@query], post: post)
    end

    test "follows next_page_token and collects every page" do
      page1 = %{"vulns" => [@osv_vuln], "next_page_token" => "t1"}
      page2 = %{"vulns" => [%{@osv_vuln | "id" => "OSV-2"}]}

      post = fn body ->
        case body.queries do
          [%{"page_token" => "t1"}] -> {:ok, %{"results" => [page2]}}
          _ -> {:ok, %{"results" => [page1]}}
        end
      end

      {:ok, found, []} = Osv.fetch([@query], post: post)
      assert length(found[@query]) == 2
    end

    test "a query still paged after the page limit is reported as truncated, not silently cut" do
      always_more = fn _ ->
        {:ok, %{"results" => [%{"vulns" => [@osv_vuln], "next_page_token" => "more"}]}}
      end

      {:ok, _found, truncated} = Osv.fetch([@query], post: always_more)
      assert truncated == [@query]
    end

    test "a failed request is an error, not an empty result" do
      post = fn _ -> {:error, :timeout} end
      assert {:error, {:osv_unavailable, :timeout}} = Osv.fetch([@query], post: post)
    end

    test "a result count that does not match the queries is an error" do
      post = fn _ -> {:ok, %{"results" => []}} end
      assert {:error, {:osv_bad_response, _}} = Osv.fetch([@query], post: post)
    end
  end

  describe "NVD" do
    @nvd_cve %{
      "id" => "CVE-2021-23337",
      "descriptions" => [
        %{"lang" => "es", "value" => "ignorar"},
        %{"lang" => "en", "value" => "Command injection in lodash"}
      ],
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
      },
      "references" => [%{"url" => "https://nvd.nist.gov/vuln/detail/CVE-2021-23337"}]
    }

    test "record takes the English description and the v3.1 score" do
      rec = Nvd.record(@nvd_cve)
      assert rec.summary == "Command injection in lodash"
      assert rec.score == 7.2
      assert rec.severity == "high"
    end

    test "a score that disagrees with its vector is flagged" do
      rec = Nvd.record(@nvd_cve)
      assert rec.score_mismatch
    end

    test "enrich attaches NVD to the OSV finding for the same CVE and records both sources" do
      {:ok, found, []} =
        Osv.fetch([@query], post: fn _ -> {:ok, %{"results" => [%{"vulns" => [@osv_vuln]}]}} end)

      [osv] = found[@query]
      enriched = Nvd.enrich([osv], %{"CVE-2021-23337" => Nvd.record(@nvd_cve)})

      [f] = enriched
      assert Enum.sort(f.sources) == ["nvd", "osv"]
      assert f.score_source == "nvd"
      assert f.cvss_score == 7.2
      assert f.package == "lodash"
    end

    test "a finding with no NVD record is left unchanged" do
      f = %Finding{
        id: "X",
        cve: "CVE-0-0",
        sources: ["osv"],
        ecosystem: "npm",
        package: "p",
        version: "1"
      }

      assert Nvd.enrich([f], %{}) == [f]
    end

    test "fetch spaces requests and returns the records it got" do
      get = fn url, _headers ->
        id = url |> URI.parse() |> Map.get(:query) |> URI.decode_query() |> Map.fetch!("cveId")
        {:ok, 200, %{"vulnerabilities" => [%{"cve" => %{@nvd_cve | "id" => id}}]}}
      end

      test_pid = self()
      sleep = fn ms -> send(test_pid, {:slept, ms}) end

      {:ok, records, []} = Nvd.fetch(["CVE-1", "CVE-2"], get: get, sleep: sleep)
      assert Map.keys(records) |> Enum.sort() == ["CVE-1", "CVE-2"]
      assert_received {:slept, 6_500}
      refute_received {:slept, _}
    end

    test "rate limiting stops the fetch and names every id not yet fetched" do
      get = fn url, _headers ->
        if String.ends_with?(url, "cveId=CVE-2"),
          do: {:ok, 403, %{}},
          else: {:ok, 200, %{"vulnerabilities" => [%{"cve" => @nvd_cve}]}}
      end

      assert {:ok, records, missing, :rate_limited} =
               Nvd.fetch(["CVE-2021-23337", "CVE-2", "CVE-3"], get: get, sleep: fn _ -> :ok end)

      assert Map.keys(records) == ["CVE-2021-23337"]
      assert missing == ["CVE-2", "CVE-3"]
    end
  end

  describe "GitHub advisories" do
    @gh_adv %{
      "ghsa_id" => "GHSA-p6mc-m468-83gw",
      "cve_id" => "CVE-2021-23337",
      "summary" => "Command injection in lodash",
      "severity" => "high",
      "cvss" => %{
        "score" => 7.2,
        "vector_string" => "CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:H/I:H/A:H"
      },
      "html_url" => "https://github.com/advisories/GHSA-p6mc-m468-83gw",
      "vulnerabilities" => [
        %{
          "package" => %{"ecosystem" => "npm", "name" => "lodash"},
          "first_patched_version" => "4.17.21"
        },
        %{
          "package" => %{"ecosystem" => "npm", "name" => "other"},
          "first_patched_version" => "9.9.9"
        }
      ]
    }

    test "parses an advisory: score from the vector, GitHub fixed version for this package" do
      [f] = Ghsa.parse_list([@gh_adv], @query)

      assert f.cve == "CVE-2021-23337"
      assert f.id == "GHSA-p6mc-m468-83gw"
      assert f.cvss_score == 8.1
      assert f.score_source == "ghsa"
      assert f.fixed_versions == ["4.17.21"]
      assert f.sources == ["ghsa"]
    end

    test "fetch passes ecosystem and affects to GitHub" do
      test_pid = self()

      get = fn url, headers ->
        send(test_pid, {:url, url, headers})
        {:ok, 200, [@gh_adv]}
      end

      {:ok, %{@query => [_]}, []} = Ghsa.fetch([@query], get: get, token: "")

      assert_received {:url, url, headers}
      assert url =~ "ecosystem=npm"
      assert url =~ "affects=lodash%404.17.20"
      refute Enum.any?(headers, fn {k, _} -> k == "authorization" end)
    end

    test "rate limiting returns what was fetched and the rest as failed" do
      get = fn url, _ ->
        if url =~ "lodash", do: {:ok, 200, [@gh_adv]}, else: {:ok, 403, []}
      end

      q2 = {"npm", "express", "4.18.2"}

      assert {:ok, results, failed, :rate_limited} =
               Ghsa.fetch([@query, q2], get: get, token: "")

      assert Map.has_key?(results, @query)
      assert failed == [q2]
    end
  end

  describe "merging sources" do
    test "the same CVE from OSV and GHSA is one finding; the NVD score wins over both" do
      osv = %Finding{
        id: "GHSA-x",
        cve: "CVE-9",
        ecosystem: "npm",
        package: "p",
        version: "1",
        sources: ["osv"],
        cvss_score: 9.8,
        cvss_vector: "v",
        score_source: "osv",
        fixed_versions: ["2"]
      }

      gh = %Finding{
        id: "GHSA-x",
        cve: "CVE-9",
        ecosystem: "npm",
        package: "p",
        version: "1",
        sources: ["ghsa"],
        cvss_score: 7.5,
        cvss_vector: "w",
        score_source: "ghsa",
        fixed_versions: ["3"]
      }

      nvd = %Finding{
        id: "CVE-9",
        cve: "CVE-9",
        sources: ["nvd"],
        cvss_score: 8.1,
        cvss_vector: "z",
        score_source: "nvd"
      }

      [f] = Finding.merge([osv, gh, nvd])

      assert Enum.sort(f.sources) == ["ghsa", "nvd", "osv"]
      assert f.cvss_score == 8.1
      assert f.score_source == "nvd"
      assert f.fixed_versions == ["2", "3"]
      assert f.package == "p"
    end

    test "without NVD, GHSA beats OSV for the score" do
      osv = %Finding{
        id: "a",
        cve: "CVE-1",
        ecosystem: "npm",
        package: "p",
        version: "1",
        sources: ["osv"],
        cvss_score: 9.8,
        score_source: "osv"
      }

      gh = %Finding{
        id: "a",
        cve: "CVE-1",
        ecosystem: "npm",
        package: "p",
        version: "1",
        sources: ["ghsa"],
        cvss_score: 7.5,
        score_source: "ghsa"
      }

      [f] = Finding.merge([osv, gh])
      assert f.score_source == "ghsa"
    end

    test "different CVEs stay separate findings" do
      a = %Finding{
        id: "A",
        cve: "CVE-1",
        ecosystem: "npm",
        package: "p",
        version: "1",
        sources: ["osv"]
      }

      b = %Finding{
        id: "B",
        cve: "CVE-2",
        ecosystem: "npm",
        package: "p",
        version: "1",
        sources: ["osv"]
      }

      assert length(Finding.merge([a, b])) == 2
    end
  end
end
