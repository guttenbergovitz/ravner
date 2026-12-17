defmodule Ravner.Policy.BaselineTest do
  use ExUnit.Case, async: true

  alias Ravner.Policy
  alias Ravner.Policy.Baseline
  alias Ravner.Vulns.Finding

  defp finding(attrs) do
    struct(
      Finding,
      Map.merge(
        %{
          id: "GHSA-aaaa",
          cve: "CVE-2024-1",
          aliases: [],
          ecosystem: "npm",
          package: "lodash",
          version: "4.17.20",
          severity: "high"
        },
        Map.new(attrs)
      )
    )
  end

  defp comp(name, status \\ "scanned"),
    do: %{ecosystem: "npm", name: name, version: "1.0.0", status: status}

  defp snapshot!(findings, components, opts \\ []) do
    {:ok, b} =
      Baseline.build(findings, components, Keyword.merge([lock_file: "package-lock.json"], opts))

    b
  end

  describe "build/3" do
    test "refuses an incomplete scan" do
      assert {:error, {:incomplete, [purl]}} =
               Baseline.build([], [comp("lodash"), comp("express", "failed")])

      assert purl == "pkg:npm/express@1.0.0"
    end

    test "records every alias as a key, sorted and unique" do
      f = finding(aliases: ["GHSA-aaaa", "OSV-1"])
      b = snapshot!([f], [comp("lodash")])

      assert b.finding_keys == Enum.sort(b.finding_keys)
      assert "pkg:npm/lodash@4.17.20|CVE-2024-1" in b.finding_keys
      assert "pkg:npm/lodash@4.17.20|GHSA-aaaa" in b.finding_keys
      assert "pkg:npm/lodash@4.17.20|OSV-1" in b.finding_keys
      assert length(b.finding_keys) == length(Enum.uniq(b.finding_keys))
    end
  end

  describe "delta/3" do
    test "no baseline: everything is new" do
      f = finding([])
      d = Baseline.delta([f], [], nil)
      assert d.new == [f]
      assert d.existing == []
    end

    test "known finding is existing; unseen one is new" do
      old = finding([])
      b = snapshot!([old], [comp("lodash")])

      fresh = finding(cve: "CVE-2025-9", id: "GHSA-zzzz", aliases: [])
      d = Baseline.delta([old, fresh], ["pkg:npm/lodash@4.17.20"], b)

      assert d.existing == [old]
      assert d.new == [fresh]
    end

    test "a match on any alias counts as known" do
      b = snapshot!([finding(aliases: ["GHSA-aaaa"], cve: nil)], [comp("lodash")])
      now = finding(cve: "CVE-2024-1", id: "GHSA-aaaa", aliases: [])

      d = Baseline.delta([now], ["pkg:npm/lodash@4.17.20"], b)
      assert d.existing == [now]
      assert d.new == []
    end

    test "a finding gone from a scanned component is resolved" do
      old = finding([])
      b = snapshot!([old], [comp("lodash")])

      d = Baseline.delta([], ["pkg:npm/lodash@4.17.20"], b)
      # Both keys of the old finding (CVE and GHSA) are resolved.
      assert d.resolved == b.finding_keys
      assert d.not_observed == []
    end

    test "a finding on an unscanned component is not observed, never resolved" do
      old = finding([])
      b = snapshot!([old], [comp("lodash")])

      d = Baseline.delta([], [], b)
      assert d.resolved == []
      assert length(d.not_observed) == 2
    end

    test "the same CVE in another package does not match" do
      b = snapshot!([finding([])], [comp("lodash")])
      other = finding(package: "minimist")

      d = Baseline.delta([other], ["pkg:npm/minimist@4.17.20"], b)
      assert d.new == [other]
    end
  end

  describe "compare_scope/2" do
    test "same configuration is compatible with no warnings" do
      b = snapshot!([], [comp("lodash")], skip_dev_deps: false)

      assert {true, [], 0, 0} =
               Baseline.compare_scope(
                 [
                   lock_file: "package-lock.json",
                   skip_dev_deps: false,
                   scanned_purls: ["pkg:npm/lodash@1.0.0"]
                 ],
                 b
               )
    end

    test "changed dev-dependency handling is incompatible and says why" do
      b = snapshot!([], [comp("lodash")], skip_dev_deps: false)

      {compatible?, warnings, _, _} =
        Baseline.compare_scope(
          [lock_file: "package-lock.json", skip_dev_deps: true, scanned_purls: []],
          b
        )

      refute compatible?
      assert Enum.any?(warnings, &(&1 =~ "skip_dev_deps changed (false -> true)"))
    end

    test "counts added and removed components" do
      b = snapshot!([], [comp("lodash"), comp("minimist")])

      {_, warnings, added, removed} =
        Baseline.compare_scope(
          [
            lock_file: "package-lock.json",
            scanned_purls: ["pkg:npm/lodash@1.0.0", "pkg:npm/express@1.0.0"]
          ],
          b
        )

      assert {added, removed} == {1, 1}
      assert Enum.any?(warnings, &(&1 =~ "1 added, 1 removed"))
    end
  end

  describe "persistence" do
    test "encode and decode keep keys and scope" do
      b = snapshot!([finding([])], [comp("lodash")])
      {:ok, back} = b |> Baseline.encode() |> Baseline.decode()

      assert back.finding_keys == b.finding_keys
      assert back.scope["scanned_purls"] == ["pkg:npm/lodash@1.0.0"]
      assert back.scope["config_fingerprint"] == b.scope["config_fingerprint"]
      assert back.lock_file == "package-lock.json"
    end

    test "decode rejects something that is not a snapshot" do
      assert {:error, :invalid_baseline} = Baseline.decode(~s({"hello": 1}))
      assert {:error, :invalid_baseline} = Baseline.decode("not json")
    end
  end

  describe "with policy" do
    test "new findings feed new_only rules" do
      old = finding([])
      b = snapshot!([old], [comp("lodash")])
      fresh = finding(cve: "CVE-2025-9", id: "GHSA-zzzz", aliases: [])

      {:ok, policy} =
        Policy.parse(
          "version: 1\nrules:\n  - name: new-block\n    decision: BLOCK\n    new_only: true\n"
        )

      d = Baseline.delta([old, fresh], ["pkg:npm/lodash@4.17.20"], b)
      result = Policy.evaluate([old, fresh], policy, new: Baseline.new_keys(d))

      assert Enum.map(result.decisions, & &1.decision) == ["ALLOW", "BLOCK"]
    end
  end
end
