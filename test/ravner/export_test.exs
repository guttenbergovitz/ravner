defmodule Ravner.ExportTest do
  use ExUnit.Case, async: true

  alias Ravner.Export
  alias Ravner.Policy
  alias Ravner.Vulns.Finding

  @now ~D[2026-12-18]

  defp finding(attrs) do
    struct(
      Finding,
      Map.merge(
        %{
          id: "GHSA-1",
          cve: "CVE-2024-1",
          ecosystem: "npm",
          package: "lodash",
          version: "4.17.20",
          severity: "high",
          cvss_score: 7.5,
          summary: "Prototype pollution",
          fixed_versions: ["4.17.21"],
          sources: ["osv", "nvd"],
          kev_status: "not_listed"
        },
        Map.new(attrs)
      )
    )
  end

  defp policy do
    {:ok, p} =
      Policy.parse("""
      version: 1
      rules:
        - name: critical-block
          decision: BLOCK
          min_severity: critical
        - name: high-review
          decision: REVIEW
          min_severity: high
      """)

    p
  end

  defp evaluated(findings) do
    rows = Export.rows(findings, Policy.evaluate(findings, policy(), now: @now))
    {rows, Policy.evaluate(findings, policy(), now: @now)}
  end

  describe "rows/2" do
    test "sorted by decision then severity; BLOCK first" do
      fs = [
        finding(id: "a", cve: "CVE-A", severity: "medium"),
        finding(id: "b", cve: "CVE-B", severity: "critical"),
        finding(id: "c", cve: "CVE-C", severity: "high")
      ]

      {rows, _} = evaluated(fs)
      assert Enum.map(rows, & &1["decision"]) == ["BLOCK", "REVIEW", "ALLOW"]
    end

    test "a finding with no decision is UNEVALUATED, never ALLOW" do
      f = finding([])
      rows = Export.rows([f], %{decisions: []})

      assert [%{"decision" => "UNEVALUATED"}] = rows
    end

    test "carries rule, exception and reasons from the evaluation" do
      {rows, _} = evaluated([finding(severity: "critical")])
      [r] = rows

      assert r["matched_rule"] == "critical-block"
      assert r["reasons"] != []
      assert r["finding_key"] =~ "lodash@4.17.20"
    end
  end

  describe "json/2" do
    test "wraps overall, counts and rows" do
      {rows, eval} = evaluated([finding(severity: "critical")])
      doc = eval |> then(&Export.json(rows, &1)) |> Jason.decode!()

      assert doc["overall"] == "BLOCK"
      assert doc["counts"]["block"] == 1
      assert [%{"decision" => "BLOCK"}] = doc["findings"]
    end
  end

  describe "csv/1" do
    test "header and one row; lists joined; booleans as text" do
      {rows, _} = evaluated([finding(severity: "critical")])
      [header, line] = rows |> Export.csv() |> String.split("\n", trim: true)

      assert header =~ "decision,severity,cve"
      assert line =~ "BLOCK,critical,CVE-2024-1,lodash"
      assert line =~ "4.17.21"
      assert line =~ "osv; nvd"
    end

    test "quotes cells with commas and doubles embedded quotes" do
      r = %{"decision" => "ALLOW", "reasons" => ["ok, really \"yes\""]}
      line = r |> List.wrap() |> Export.csv() |> String.split("\n", trim: true) |> List.last()
      assert line =~ ~s("ok, really ""yes""")
    end

    test "formula-like cells are neutralised" do
      r = %{"decision" => "ALLOW", "package" => "=HYPERLINK(\"http://x\")", "reasons" => []}
      line = [r] |> Export.csv() |> String.split("\n", trim: true) |> List.last()
      assert String.contains?(line, "'=HYPERLINK")
    end
  end

  describe "markdown/2" do
    test "verdict, counts and a table with escaped pipes" do
      {rows, eval} = evaluated([finding(severity: "critical", summary: "a|b")])
      md = Export.markdown(rows, eval)

      assert md =~ "**Overall:** BLOCK"
      assert md =~ "| BLOCK | REVIEW | ALLOW | Accepted |"
      assert md =~ "| BLOCK | critical | CVE-2024-1 | lodash |"
    end

    test "no findings says so" do
      md = Export.markdown([], %{overall: "ALLOW", counts: %{}})
      assert md =~ "No findings."
    end
  end

  describe "sarif/2" do
    test "2.1.0 envelope, rules deduplicated, levels mapped" do
      fs = [
        finding(id: "g1", cve: "CVE-1", severity: "critical"),
        finding(id: "g2", cve: "CVE-2", severity: "high"),
        finding(id: "g3", cve: "CVE-2", package: "other", severity: "high")
      ]

      {rows, _} = evaluated(fs)
      log = Export.sarif(rows, artifact: "package-lock.json")

      assert log["version"] == "2.1.0"
      [run] = log["runs"]
      assert run["tool"]["driver"]["name"] == "Ravner"

      rule_ids = Enum.map(run["tool"]["driver"]["rules"], & &1["id"])
      assert Enum.sort(rule_ids) == ["CVE-1", "CVE-2"]

      levels = Enum.map(run["results"], & &1["level"])
      assert levels == ["error", "warning", "warning"]
    end

    test "each result has a stable fingerprint and a location" do
      {rows, _} = evaluated([finding(severity: "critical")])

      [result] =
        Export.sarif(rows, artifact: "package-lock.json")["runs"] |> hd() |> Map.fetch!("results")

      assert result["partialFingerprints"]["ravnerFindingKey"] =~ "lodash"

      assert [%{"physicalLocation" => %{"artifactLocation" => %{"uri" => "package-lock.json"}}}] =
               result["locations"]
    end

    test "accepted risk is a note and names the exception" do
      p =
        policy()
        |> Map.put(:exceptions, [
          %Policy.Exception{
            id: "EX-9",
            package: "lodash",
            all_versions: true,
            owner: "team",
            reason: "tracked",
            expires_at: ~D[2027-12-31]
          }
        ])

      f = finding(severity: "critical")
      rows = Export.rows([f], Policy.evaluate([f], p, now: @now))
      [result] = Export.sarif(rows)["runs"] |> hd() |> Map.fetch!("results")

      assert result["level"] == "note"
      assert result["properties"]["exception"] == "EX-9"
      assert result["properties"]["acceptedRisk"] == true
    end
  end
end
