defmodule Ravner.PolicyTest do
  use ExUnit.Case, async: true

  alias Ravner.Policy
  alias Ravner.Vulns.Finding

  @now ~D[2026-12-18]

  @base_policy """
  version: 1
  rules:
    - name: kev-block
      decision: BLOCK
      known_exploited: true
      production_only: true
      description: actively exploited in production
    - name: critical-block
      decision: BLOCK
      min_severity: critical
      production_only: true
    - name: high-review
      decision: REVIEW
      min_severity: high
      production_only: true
  """

  defp finding(attrs) do
    struct(
      Finding,
      Map.merge(
        %{
          id: "GHSA-x",
          cve: "CVE-2024-1",
          ecosystem: "npm",
          package: "lodash",
          version: "4.17.20",
          severity: "high",
          cvss_score: 7.5,
          epss_score: 0.2,
          kev_status: "not_listed"
        },
        Map.new(attrs)
      )
    )
  end

  defp policy!(yaml) do
    {:ok, p} = Policy.parse(yaml)
    p
  end

  defp exception_yaml(extra) do
    """
    #{@base_policy}
    exceptions:
      - id: EX-1
        package: lodash
        version: "4.17.20"
        owner: team-payments
        reason: upgrade blocked by upstream, tracked in ticket
        expires_at: "2027-03-31"
    #{extra}
    """
  end

  describe "parse/1" do
    test "accepts a valid policy" do
      assert {:ok, %Policy{rules: rules, exceptions: []}} = Policy.parse(@base_policy)
      assert length(rules) == 3
    end

    test "rejects an unknown decision" do
      assert {:error, msg} = Policy.parse("version: 1\nrules:\n  - decision: MAYBE\n")
      assert msg =~ "decision must be one of"
    end

    test "rejects a policy with no rules" do
      assert {:error, msg} = Policy.parse("version: 1\nrules: []\n")
      assert msg =~ "at least one rule"
    end

    test "rejects an unsupported version" do
      assert {:error, msg} = Policy.parse("version: 2\nrules:\n  - decision: ALLOW\n")
      assert msg =~ "unsupported policy version"
    end

    test "rejects invalid YAML" do
      assert {:error, msg} = Policy.parse("version: [1, \n")
      assert msg =~ "invalid YAML"
    end

    test "rejects a severity outside the known set" do
      assert {:error, msg} =
               Policy.parse("version: 1\nrules:\n  - decision: BLOCK\n    min_severity: severe\n")

      assert msg =~ "min_severity must be one of"
    end

    test "rejects a CVSS threshold out of range" do
      assert {:error, msg} =
               Policy.parse("version: 1\nrules:\n  - decision: BLOCK\n    min_cvss: 11\n")

      assert msg =~ "min_cvss"
    end

    test "exception needs an owner, a reason and an expiry" do
      base =
        "version: 1\nrules:\n  - decision: ALLOW\nexceptions:\n  - id: E\n    package: a\n    version: '1'\n"

      assert {:error, m1} = Policy.parse(base <> "    reason: r\n    expires_at: '2027-01-01'\n")
      assert m1 =~ "owner is required"

      assert {:error, m2} = Policy.parse(base <> "    owner: o\n    expires_at: '2027-01-01'\n")
      assert m2 =~ "reason is required"

      assert {:error, m3} = Policy.parse(base <> "    owner: o\n    reason: r\n")
      assert m3 =~ "expires_at is required"

      assert {:error, m4} =
               Policy.parse(base <> "    owner: o\n    reason: r\n    expires_at: 'next year'\n")

      assert m4 =~ "ISO 8601"
    end

    test "exception scope: package with version or all_versions, or global; never a wildcard" do
      head =
        "version: 1\nrules:\n  - decision: ALLOW\nexceptions:\n  - id: E\n    owner: o\n    reason: r\n    expires_at: '2027-01-01'\n"

      assert {:error, m1} = Policy.parse(head)
      assert m1 =~ "scope needs"

      assert {:error, m2} = Policy.parse(head <> "    package: a\n")
      assert m2 =~ "scope needs"

      assert {:error, m3} =
               Policy.parse(head <> "    package: a\n    version: '1'\n    all_versions: true\n")

      assert m3 =~ "not both"

      assert {:error, m4} = Policy.parse(head <> "    global: true\n    package: a\n")
      assert m4 =~ "global exceptions take no"

      assert {:ok, _} = Policy.parse(head <> "    package: a\n    all_versions: true\n")
      assert {:ok, _} = Policy.parse(head <> "    global: true\n")
    end

    test "duplicate exception ids are rejected" do
      dup =
        exception_yaml(
          "  - id: EX-1\n    package: x\n    version: '1'\n    owner: o\n    reason: r\n    expires_at: '2027-01-01'\n"
        )

      assert {:error, msg} = Policy.parse(dup)
      assert msg =~ "duplicate exception id EX-1"
    end

    test "strict_exceptions requires approval_id" do
      strict = "strict_exceptions: true\n" <> exception_yaml("")
      assert {:error, msg} = Policy.parse(strict)
      assert msg =~ "requires approval_id"

      assert {:ok, _} =
               Policy.parse(
                 String.replace(strict, "expires_at:", "approval_id: CHG-42\n    expires_at:")
               )
    end
  end

  describe "evaluate/3 rules" do
    test "KEV listed in production is BLOCK" do
      p = policy!(@base_policy)
      r = Policy.evaluate([finding(kev_status: "listed", severity: "medium")], p, now: @now)

      [d] = r.decisions
      assert d.decision == "BLOCK"
      assert d.matched_rule == "kev-block"
      assert r.overall == "BLOCK"
    end

    test "critical is BLOCK, high is REVIEW, medium is ALLOW" do
      p = policy!(@base_policy)

      r =
        Policy.evaluate(
          [
            finding(id: "a", severity: "critical"),
            finding(id: "b", severity: "high"),
            finding(id: "c", severity: "medium")
          ],
          p,
          now: @now
        )

      assert Enum.map(r.decisions, & &1.decision) == ["BLOCK", "REVIEW", "ALLOW"]
      assert r.counts == %{block: 1, review: 1, allow: 1, accepted: 0}
    end

    test "first matching rule wins" do
      p = policy!(@base_policy)

      [d] =
        Policy.evaluate([finding(severity: "critical", kev_status: "listed")], p, now: @now).decisions

      assert d.matched_rule == "kev-block"
    end

    test "unknown production status counts as production (stricter)" do
      p = policy!(@base_policy)
      [d] = Policy.evaluate([finding(severity: "high")], p, now: @now).decisions
      assert d.decision == "REVIEW"
    end

    test "a dependency outside the production set is not production" do
      p = policy!(@base_policy)
      prod = MapSet.new([{"npm", "other", "1.0.0"}])
      [d] = Policy.evaluate([finding(severity: "high")], p, now: @now, production: prod).decisions
      assert d.decision == "ALLOW"
      assert d.matched_rule == nil
    end

    test "no matching rule is ALLOW with an explanation" do
      p = policy!("version: 1\nrules:\n  - decision: BLOCK\n    min_severity: critical\n")
      [d] = Policy.evaluate([finding(severity: "low")], p, now: @now).decisions
      assert d.decision == "ALLOW"
      assert d.reasons == ["no rule matched; allowed"]
    end

    test "min_cvss and min_epss do not match a missing score" do
      p = policy!("version: 1\nrules:\n  - decision: BLOCK\n    min_epss: 0.5\n")
      [d] = Policy.evaluate([finding(epss_score: nil)], p, now: @now).decisions
      assert d.decision == "ALLOW"
    end

    test "new_only rules never match without a baseline set" do
      p = policy!("version: 1\nrules:\n  - decision: BLOCK\n    new_only: true\n")
      assert [%{decision: "ALLOW"}] = Policy.evaluate([finding([])], p, now: @now).decisions

      new =
        MapSet.new([Enum.at(Policy.evaluate([finding([])], p, now: @now).decisions, 0).finding])

      assert [%{decision: "BLOCK"}] =
               Policy.evaluate([finding([])], p, now: @now, new: new).decisions
    end

    test "no findings is ALLOW" do
      assert %{overall: "ALLOW", decisions: []} =
               Policy.evaluate([], policy!(@base_policy), now: @now)
    end
  end

  describe "evaluate/3 exceptions" do
    test "an active exception accepts a matching HIGH finding, with its owner in the explanation" do
      p = policy!(exception_yaml(""))
      [d] = Policy.evaluate([finding(severity: "high")], p, now: @now).decisions

      assert d.decision == "ALLOW"
      assert d.accepted_risk
      assert d.exception == "EX-1"
      assert Enum.any?(d.reasons, &(&1 =~ "team-payments"))
      assert Enum.any?(d.reasons, &(&1 =~ "2027-03-31"))
    end

    test "an exception does not accept a different version" do
      p = policy!(exception_yaml(""))

      [d] =
        Policy.evaluate([finding(severity: "high", version: "4.17.21")], p, now: @now).decisions

      assert d.decision == "REVIEW"
      refute d.accepted_risk
    end

    test "all_versions covers every version of the package" do
      yaml = String.replace(exception_yaml(""), ~s(version: "4.17.20"), "all_versions: true")
      p = policy!(yaml)
      [d] = Policy.evaluate([finding(severity: "high", version: "9.9.9")], p, now: @now).decisions
      assert d.accepted_risk
    end

    test "max_severity limits what an exception can accept" do
      yaml =
        String.replace(
          exception_yaml(""),
          "    package: lodash",
          "    package: lodash\n    max_severity: high"
        )

      p = policy!(yaml)

      [d] = Policy.evaluate([finding(severity: "critical")], p, now: @now).decisions
      assert d.decision == "BLOCK"
      refute d.accepted_risk
      assert Enum.any?(d.reasons, &(&1 =~ "does not cover critical"))
    end

    test "an expired exception is not applied and says so" do
      p = policy!(exception_yaml(""))
      [d] = Policy.evaluate([finding(severity: "high")], p, now: ~D[2027-04-01]).decisions

      assert d.decision == "REVIEW"
      refute d.accepted_risk
      assert Enum.any?(d.reasons, &(&1 =~ "EX-1 expired on 2027-03-31"))
    end

    test "an exception still applies on its last day" do
      p = policy!(exception_yaml(""))
      [d] = Policy.evaluate([finding(severity: "high")], p, now: ~D[2027-03-31]).decisions
      assert d.accepted_risk
    end

    test "a global exception accepts any package" do
      p =
        policy!(
          "version: 1\nrules:\n  - decision: BLOCK\n    min_severity: high\nexceptions:\n  - id: G\n    global: true\n    owner: o\n    reason: r\n    expires_at: '2027-01-01'\n"
        )

      [d] =
        Policy.evaluate([finding(severity: "high", package: "anything")], p, now: @now).decisions

      assert d.accepted_risk
    end
  end

  describe "explain" do
    test "every decision carries at least one reason" do
      p = policy!(exception_yaml(""))

      r =
        Policy.evaluate(
          [
            finding(id: "a", severity: "critical"),
            finding(id: "b", severity: "high"),
            finding(id: "c", severity: "low")
          ],
          p,
          now: @now
        )

      assert Enum.all?(r.decisions, &(&1.reasons != []))
    end
  end
end
