defmodule Ravner.Policy.EvidenceTest do
  use ExUnit.Case, async: true

  alias Ravner.Policy
  alias Ravner.Policy.Evidence
  alias Ravner.Vulns.Finding

  @now ~D[2026-12-18]

  defp counts(overrides) do
    Map.merge(
      %{total: 10, scanned: 10, failed: 0, skipped: 0, unsupported: 0},
      Map.new(overrides)
    )
  end

  describe "assess/1" do
    test "all scanned is complete" do
      assert {:complete, []} = Evidence.assess(counts([]))
    end

    test "failed or unsupported lookups are partial, with notes" do
      assert {:partial, notes} = Evidence.assess(counts(scanned: 8, failed: 2))
      assert Enum.any?(notes, &(&1 =~ "2 package(s) failed"))

      assert {:partial, _} = Evidence.assess(counts(scanned: 9, unsupported: 1))
    end

    test "intentional exclusions do not make a scan partial" do
      assert {:complete, notes} = Evidence.assess(counts(scanned: 7, skipped: 3))
      assert Enum.any?(notes, &(&1 =~ "excluded from scope"))
    end

    test "nothing scanned, all excluded, is unverified" do
      assert {:unverified, _} = Evidence.assess(counts(total: 4, scanned: 0, skipped: 4))
    end

    test "no dependencies at all is unverified" do
      assert {:unverified, _} = Evidence.assess(counts(total: 0, scanned: 0))
    end

    test "counters that do not add up are invalid" do
      assert {:invalid, [msg]} = Evidence.assess(counts(scanned: 5))
      assert msg =~ "Inconsistent scan coverage"
    end

    test "negative counters are invalid" do
      assert {:invalid, _} = Evidence.assess(counts(failed: -1, scanned: 11))
    end

    test "duplicate identities are invalid" do
      assert {:invalid, [msg]} = Evidence.assess(Map.put(counts([]), :duplicates, 2))
      assert msg =~ "duplicate"
    end

    test "missing coverage is not_assessed, not a pass" do
      assert {:not_assessed, _} = Evidence.assess(nil)
    end
  end

  describe "Policy.evaluate/3 with evidence" do
    defp policy(extra \\ "") do
      {:ok, p} =
        Policy.parse("""
        version: 1
        rules:
          - name: kev-block
            decision: BLOCK
            known_exploited: true
        #{extra}
        """)

      p
    end

    defp finding(attrs) do
      struct(
        Finding,
        Map.merge(
          %{
            id: "GHSA-1",
            cve: "CVE-1",
            ecosystem: "npm",
            package: "p",
            version: "1",
            severity: "low",
            kev_status: "not_listed",
            epss_status: "ok"
          },
          Map.new(attrs)
        )
      )
    end

    test "complete evidence and clean findings: ALLOW" do
      r = Policy.evaluate([finding([])], policy(), now: @now, scan: counts([]))
      assert r.overall == "ALLOW"
      assert r.evidence_state == :complete
      refute r.scan_incomplete
    end

    test "failed lookups block by default (fail_on_scan_error)" do
      r = Policy.evaluate([finding([])], policy(), now: @now, scan: counts(scanned: 9, failed: 1))
      assert r.scan_incomplete
      assert r.overall == "BLOCK"
    end

    test "fail_on_scan_error: false lets a partial scan decide on its own findings" do
      r =
        Policy.evaluate([finding([])], policy("fail_on_scan_error: false"),
          now: @now,
          scan: counts(scanned: 9, failed: 1)
        )

      refute r.scan_incomplete
      assert r.overall == "ALLOW"
    end

    test "invalid evidence overrides an exception-accepted ALLOW" do
      p =
        policy()
        |> Map.put(:exceptions, [
          %Policy.Exception{
            id: "EX",
            global: true,
            owner: "o",
            reason: "r",
            expires_at: ~D[2027-01-01]
          }
        ])

      f = finding(kev_status: "listed")
      r = Policy.evaluate([f], p, now: @now, scan: counts(scanned: 5))

      assert r.evidence_state == :invalid
      assert r.overall == "BLOCK"
    end

    test "not_assessed does not override decisions" do
      r = Policy.evaluate([finding([])], policy(), now: @now)
      assert r.evidence_state == :not_assessed
      assert r.overall == "ALLOW"
    end
  end

  describe "threat intelligence fallback" do
    defp kev_policy(extra \\ "") do
      {:ok, p} =
        Policy.parse("""
        version: 1
        #{extra}
        rules:
          - name: kev-block
            decision: BLOCK
            known_exploited: true
        """)

      p
    end

    test "unverified KEV falls back to REVIEW by default" do
      f = %Finding{
        id: "a",
        cve: "CVE-1",
        ecosystem: "npm",
        package: "p",
        version: "1",
        severity: "low",
        kev_status: "unknown"
      }

      # The KEV rule needs a listed CVE; unverified does not match it, so the fallback applies.
      [d] = Policy.evaluate([f], kev_policy(), now: @now).decisions

      assert d.decision == "REVIEW"
      assert d.matched_rule == "threat-intel/unavailable"

      # Without a KEV rule, unverified KEV is not needed, so nothing changes.
      {:ok, nokev} =
        Policy.parse(
          "version: 1\nrules:\n  - name: crit\n    decision: BLOCK\n    min_severity: critical\n"
        )

      [d2] = Policy.evaluate([f], nokev, now: @now).decisions
      assert d2.decision == "ALLOW"
    end

    test "unverified KEV with a rule that does not block raises to the configured fallback" do
      {:ok, p} =
        Policy.parse("""
        version: 1
        on_threat_intel_unavailable: BLOCK
        rules:
          - name: kev-note
            decision: ALLOW
            known_exploited: true
        """)

      f = %Finding{
        id: "a",
        cve: "CVE-1",
        ecosystem: "npm",
        package: "p",
        version: "1",
        severity: "low",
        kev_status: "unknown"
      }

      [d] = Policy.evaluate([f], p, now: @now).decisions

      assert d.decision == "BLOCK"
      assert d.matched_rule == "threat-intel/unavailable"
      assert Enum.any?(d.reasons, &(&1 =~ "threat intelligence unverified"))
    end

    test "a 'missing' EPSS row is not unverified; it means FIRST has no score" do
      {:ok, p} =
        Policy.parse(
          "version: 1\nrules:\n  - name: epss\n    decision: BLOCK\n    min_epss: 0.5\n"
        )

      f = %Finding{
        id: "a",
        cve: "CVE-1",
        ecosystem: "npm",
        package: "p",
        version: "1",
        severity: "low",
        epss_status: "missing"
      }

      [d] = Policy.evaluate([f], p, now: @now).decisions
      assert d.decision == "ALLOW"
    end

    test "an accepted exception is not overridden by the fallback" do
      p =
        kev_policy()
        |> Map.put(:exceptions, [
          %Policy.Exception{
            id: "EX",
            global: true,
            owner: "o",
            reason: "r",
            expires_at: ~D[2027-01-01]
          }
        ])

      f = %Finding{
        id: "a",
        cve: "CVE-1",
        ecosystem: "npm",
        package: "p",
        version: "1",
        severity: "low",
        kev_status: "unknown"
      }

      [d] = Policy.evaluate([f], p, now: @now).decisions

      assert d.accepted_risk
      assert d.decision == "ALLOW"
    end
  end

  describe "resolution completeness" do
    test "graph defects raise ALLOW to REVIEW by default" do
      {:ok, p} = Policy.parse("version: 1\nrules:\n  - name: none\n    decision: ALLOW\n")
      r = Policy.evaluate([], p, now: @now, resolution: %{defects: true})
      assert r.overall == "REVIEW"
    end

    test "on_resolution_incomplete sets the floor" do
      {:ok, p} =
        Policy.parse(
          "version: 1\non_resolution_incomplete: BLOCK\nrules:\n  - name: none\n    decision: ALLOW\n"
        )

      r = Policy.evaluate([], p, now: @now, resolution: %{defects: true})
      assert r.overall == "BLOCK"
    end

    test "no defects: no floor" do
      {:ok, p} = Policy.parse("version: 1\nrules:\n  - name: none\n    decision: ALLOW\n")
      assert Policy.evaluate([], p, now: @now, resolution: %{defects: false}).overall == "ALLOW"
    end
  end

  describe "parsing the new keys" do
    test "rejects an unknown fallback decision" do
      assert {:error, msg} =
               Policy.parse(
                 "version: 1\non_threat_intel_unavailable: MAYBE\nrules:\n  - decision: ALLOW\n"
               )

      assert msg =~ "on_threat_intel_unavailable must be"
    end

    test "fail_on_* default to true" do
      {:ok, p} = Policy.parse("version: 1\nrules:\n  - decision: ALLOW\n")
      assert p.fail_on_scan_error
      assert p.fail_on_unsupported
    end
  end
end
