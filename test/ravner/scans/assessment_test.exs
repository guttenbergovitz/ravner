defmodule Ravner.Scans.AssessmentTest do
  use ExUnit.Case, async: true

  alias Ravner.Policy
  alias Ravner.Scans.Assessment
  alias Ravner.Vulns.Finding

  @now ~D[2026-12-18]
  @fixtures Path.expand("../../fixtures/parity", __DIR__)

  defp fixture(eco, file), do: {file, File.read!(Path.join([@fixtures, eco, file]))}

  defp npm, do: fixture("npm", "package-lock.json")
  defp uv, do: fixture("python", "uv.lock")

  defp policy(yaml \\ nil) do
    yaml =
      yaml ||
        """
        version: 1
        rules:
          - name: critical-prod
            decision: BLOCK
            min_severity: critical
            production_only: true
        """

    {:ok, p} = Policy.parse(yaml)
    p
  end

  # Returns findings only for the queries listed in `hits` (a map of {eco, name, version} => [Finding]).
  defp lookup(hits, notes \\ []) do
    fn queries, _opts ->
      {:ok, Map.new(queries, &{&1, Map.get(hits, &1, [])}), notes}
    end
  end

  defp finding(eco, pkg, ver, attrs \\ []) do
    struct(
      Finding,
      Keyword.merge(
        [
          id: "GHSA-#{pkg}",
          cve: "CVE-2026-0001",
          ecosystem: eco,
          package: pkg,
          version: ver,
          severity: "critical",
          sources: ["osv"],
          kev_status: "not_listed",
          epss_status: "ok"
        ],
        attrs
      )
    )
  end

  test "clean lockfiles with no findings: complete evidence, every package queried; fixture graph defects raise to REVIEW" do
    result =
      Assessment.run([npm(), uv()],
        policy: policy(),
        now: @now,
        lookup_fun: fn queries, _ ->
          send(self(), {:queried, length(queries)})
          {:ok, Map.new(queries, &{&1, []}), []}
        end
      )

    assert_received {:queried, 9}
    assert result.evaluation.evidence_state == :complete
    refute result.evaluation.scan_incomplete
    assert result.rows == []
    assert result.scan == %{total: 9, scanned: 9, failed: 0, skipped: 0, unsupported: 0}

    # The npm fixture is internally inconsistent: express@4.18.2 depends on utils-merge and
    # vary, which the lockfile does not contain. That is a graph defect, so REVIEW, not ALLOW.
    assert result.evaluation.overall == "REVIEW"
    assert Enum.any?(result.notes, &(&1 =~ "dependency graph incomplete"))
  end

  test "critical finding on a production package blocks, and the row explains it" do
    hits = %{{"npm", "lodash", "4.17.21"} => [finding("npm", "lodash", "4.17.21")]}

    result = Assessment.run([npm()], policy: policy(), now: @now, lookup_fun: lookup(hits))

    assert result.evaluation.overall == "BLOCK"
    [row] = result.rows
    assert row["package"] == "lodash"
    assert row["decision"] == "BLOCK"
    assert row["matched_rule"] == "critical-prod"
  end

  test "production_only rule ignores a development-only package (mocha) with the same finding" do
    hits = %{{"npm", "mocha", "10.0.0"} => [finding("npm", "mocha", "10.0.0")]}

    result = Assessment.run([npm()], policy: policy(), now: @now, lookup_fun: lookup(hits))

    [row] = result.rows
    assert row["decision"] == "ALLOW"
    assert row["package"] == "mocha"
    # Overall is REVIEW only because of the fixture graph defects, not because of mocha.
    assert result.evaluation.overall == "REVIEW"
  end

  test "failed vulnerability lookup is not a clean result: blocks by default" do
    result =
      Assessment.run([npm()],
        policy: policy(),
        now: @now,
        lookup_fun: fn _q, _ -> {:error, :timeout} end
      )

    assert result.scan.failed == 5
    assert result.evaluation.scan_incomplete
    assert result.evaluation.overall == "BLOCK"
    assert Enum.any?(result.notes, &(&1 =~ "lookup failed"))
  end

  test "unparseable lockfile: its packages are not assessed, and the scan is not complete" do
    result =
      Assessment.run([npm(), {"package-lock.json", "not json"}],
        policy: policy(),
        now: @now,
        lookup_fun: lookup(%{})
      )

    assert result.scan.unsupported == 1
    assert result.evaluation.scan_incomplete
    assert result.evaluation.overall == "BLOCK"
    assert Enum.any?(result.graphs, &match?(%{status: {:error, _}}, &1))
    assert Enum.any?(result.notes, &(&1 =~ "not parsed"))
  end

  test "unsupported lockfile name is reported, not silently skipped" do
    result =
      Assessment.run([{"Gemfile.lock", "GEM\n"}, npm()],
        policy: policy(),
        now: @now,
        lookup_fun: lookup(%{})
      )

    assert Enum.any?(result.graphs, &(&1.file == "Gemfile.lock" and &1.status != :ok))
    assert result.evaluation.scan_incomplete
  end

  test "lookup notes (for example NVD rate limit) reach the result" do
    result =
      Assessment.run([npm()],
        policy: policy(),
        now: @now,
        lookup_fun: lookup(%{}, ["NVD rate limited: 3 CVE(s) not enriched"])
      )

    assert "NVD rate limited: 3 CVE(s) not enriched" in result.notes
  end

  test "policy keys the lookup on the same ecosystem names as the parsers" do
    hits = %{{"pypi", "requests", "2.25.0"} => [finding("pypi", "requests", "2.25.0")]}

    result = Assessment.run([uv()], policy: policy(), now: @now, lookup_fun: lookup(hits))

    assert result.evaluation.overall == "BLOCK"
    assert [%{"ecosystem" => "pypi", "package" => "requests"}] = result.rows
  end

  test "rows and evaluation are exportable (JSON round trip through Export)" do
    hits = %{{"npm", "lodash", "4.17.21"} => [finding("npm", "lodash", "4.17.21")]}
    result = Assessment.run([npm()], policy: policy(), now: @now, lookup_fun: lookup(hits))

    json = Ravner.Export.json(result.rows, result.evaluation)
    assert {:ok, decoded} = Jason.decode(json)
    assert decoded["overall"] == "BLOCK"
  end

  describe "ecosystems and dependency output" do
    test "mix.lock is assessed as hex and its packages come back as dependencies" do
      lock = ~S"""
      %{
        "jason": {:hex, :jason, "1.4.1", "a", [:mix], [], "hexpm", "b"},
      }
      """

      result =
        Assessment.run([{"mix.lock", lock}], policy: policy(), now: @now, lookup_fun: lookup(%{}))

      assert [%{ecosystem: "hex", name: "jason", version: "1.4.1", type: "production"}] =
               result.dependencies
    end

    test "requirements.txt is assessed as pypi" do
      result =
        Assessment.run([{"requirements.txt", "requests==2.25.0\n"}],
          policy: policy(),
          now: @now,
          lookup_fun: lookup(%{})
        )

      assert [%{ecosystem: "pypi", name: "requests", version: "2.25.0"}] = result.dependencies
    end

    test "the built-in policy blocks a known-exploited finding even when it is not production" do
      hits = %{
        {"npm", "mocha", "10.0.0"} => [
          finding("npm", "mocha", "10.0.0", kev_status: "listed", severity: "low")
        ]
      }

      result =
        Assessment.run([npm()],
          policy: Assessment.default_policy(),
          now: @now,
          lookup_fun: lookup(hits)
        )

      assert result.evaluation.overall == "BLOCK"
    end

    test "a package.json with no lockfile is unsupported, so the scan is incomplete" do
      result =
        Assessment.run([{"package.json", "{}"}],
          policy: Assessment.default_policy(),
          now: @now,
          lookup_fun: lookup(%{})
        )

      assert result.scan.unsupported == 1
      assert result.evaluation.scan_incomplete
    end
  end

  test "a partial lookup is partial evidence, not complete, so prior findings are not erased" do
    partial = fn queries, _opts ->
      {:partial, Map.new(queries, &{&1, []}), ["GHSA failed for: lodash"], 1}
    end

    result = Assessment.run([npm()], policy: policy(), now: @now, lookup_fun: partial)

    assert result.evaluation.evidence_state == :partial
    assert result.evaluation.evidence_notes != []
  end
end
