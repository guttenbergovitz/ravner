defmodule Ravner.Governance.ScoringTest do
  use ExUnit.Case, async: true

  alias Ravner.Governance.Scoring

  @all_headers %{
    "strict-transport-security" => "max-age=31536000",
    "content-security-policy" => "default-src 'self'",
    "x-frame-options" => "DENY"
  }

  defp clean_measured do
    %{
      vulnerabilities: [],
      secrets: 0,
      ssl: %{days: 120, expired?: false},
      headers: @all_headers,
      uptime: %{up: true, ratio: 0.9995},
      ports: [80, 443]
    }
  end

  describe "full coverage" do
    test "clean and fully measured is 100, A+, complete" do
      r = Scoring.score(clean_measured())
      assert r.score == 100
      assert r.grade == "A+"
      assert r.coverage == 1.0
      refute r.incomplete?
      assert r.unmeasured == []
    end
  end

  describe "unmeasured is not clean" do
    test "an unmeasured dimension deducts nothing and is reported" do
      r = Scoring.score(Map.put(clean_measured(), :vulnerabilities, :unmeasured))
      assert r.deductions.vulnerabilities == 0
      assert r.unmeasured == [:vulnerabilities]
      assert r.coverage == Float.round(5 / 6, 4)
    end

    test "nothing measured: no deductions, but incomplete and grade capped at B" do
      r = Scoring.score(%{})
      assert r.score == 100
      assert r.coverage == 0.0
      assert r.incomplete?
      assert r.grade == "B"
    end

    test "incomplete data never reads as A+" do
      input =
        clean_measured()
        |> Map.put(:secrets, :unmeasured)
        |> Map.put(:vulnerabilities, :unmeasured)

      r = Scoring.score(input)
      assert r.coverage < 0.8
      assert r.grade == "B"
    end

    test "incomplete grade cap does not raise a low grade" do
      input = %{
        ssl: %{days: -1, expired?: true},
        headers: %{},
        uptime: %{up: false, ratio: 0.5},
        ports: [21, 22, 23, 3306, 5432]
      }

      r = Scoring.score(input)
      assert r.incomplete?
      assert r.grade == "F"
    end

    test "incomplete run says so in the drivers" do
      r = Scoring.score(%{ssl: %{days: 120, expired?: false}})
      assert Enum.any?(r.drivers, &(&1 =~ "Incomplete data"))
    end
  end

  describe "one weight table for every source" do
    test "the same CVE costs the same whether it came from a repo or a domain" do
      repo = %{key: "CVE-2024-1", severity: "high", direct: true}
      domain = %{key: "CVE-2024-1", severity: "high"}

      assert Scoring.vulnerability_points(repo) == Scoring.vulnerability_points(domain)
      assert Scoring.vulnerability_points(repo) == 10
    end

    test "the same CVE reported twice is counted once" do
      vulns = [%{key: "CVE-1", severity: "critical"}, %{key: "CVE-1", severity: "critical"}]
      r = Scoring.score(%{vulnerabilities: vulns, ssl: nil})
      assert r.deductions.vulnerabilities == 25
    end

    test "the first occurrence wins, so a repo row with KEV data beats the domain copy" do
      repo = %{key: "CVE-1", severity: "critical", kev?: true}
      domain = %{key: "CVE-1", severity: "critical"}
      r = Scoring.score(%{vulnerabilities: [repo, domain]})
      assert r.deductions.vulnerabilities == 25 + 10
    end

    test "transitive dependencies count half" do
      # 25 * 0.5 = 12.5, rounded half away from zero by Kernel.round/1
      assert Scoring.vulnerability_points(%{key: "a", severity: "critical", direct: false}) == 13
      assert Scoring.vulnerability_points(%{key: "a", severity: "critical", direct: true}) == 25
    end

    test "KEV and EPSS raise a finding; a missing EPSS adds nothing" do
      base = %{key: "a", severity: "medium"}

      assert Scoring.vulnerability_points(base) == 3
      assert Scoring.vulnerability_points(Map.put(base, :kev?, true)) == 13
      assert Scoring.vulnerability_points(Map.put(base, :epss, 0.9)) == 8
      assert Scoring.vulnerability_points(Map.put(base, :epss, nil)) == 3
    end

    test "an unknown severity is scored as medium" do
      assert Scoring.severity_points("weird") == 3
    end
  end

  describe "other dimensions" do
    test "ssl brackets" do
      assert Scoring.score(%{ssl: %{days: -2, expired?: false}}).deductions.ssl == 30
      assert Scoring.score(%{ssl: %{days: 10, expired?: false}}).deductions.ssl == 15
      assert Scoring.score(%{ssl: %{days: 20, expired?: false}}).deductions.ssl == 5
      assert Scoring.score(%{ssl: %{days: 90, expired?: false}}).deductions.ssl == 0
    end

    test "a measured empty headers map is all three headers missing (15 points), not clean" do
      assert Scoring.score(%{headers: %{}}).deductions.headers == 15
    end

    test "frame-ancestors in CSP counts as clickjacking protection" do
      h = %{
        "strict-transport-security" => "x",
        "content-security-policy" => "frame-ancestors 'none'"
      }

      assert Scoring.score(%{headers: h}).deductions.headers == 0
    end

    test "uptime: down plus SLA tiers" do
      assert Scoring.score(%{uptime: %{up: false, ratio: 0.99}}).deductions.uptime == 20
      assert Scoring.score(%{uptime: %{up: true, ratio: 0.9}}).deductions.uptime == 10
      assert Scoring.score(%{uptime: %{up: true, ratio: 0.995}}).deductions.uptime == 5
    end

    test "risky ports: 5 each, capped at 15" do
      assert Scoring.score(%{ports: [22]}).deductions.ports == 5
      assert Scoring.score(%{ports: [21, 22, 23, 3306, 5432]}).deductions.ports == 15
    end

    test "secrets: 20 each" do
      assert Scoring.score(%{secrets: 2}).deductions.secrets == 40
    end

    test "score is clamped to 0..100" do
      r = Scoring.score(%{secrets: 10})
      assert r.score == 0
      assert r.grade == "F"
    end
  end

  describe "nil is unmeasured, never a clean measurement" do
    test "nil secrets, headers and ports are reported unmeasured and deduct nothing" do
      r =
        Scoring.score(%{
          vulnerabilities: [],
          secrets: nil,
          ssl: %{days: 120, expired?: false},
          headers: nil,
          uptime: %{up: true, ratio: 0.9995},
          ports: nil
        })

      assert Enum.sort(r.unmeasured) == [:headers, :ports, :secrets]
      assert r.deductions.headers == 0
      assert r.deductions.secrets == 0
      assert r.deductions.ports == 0
      assert r.incomplete?
      assert r.grade == "B"
    end

    test "a measured zero secrets count is still measured" do
      r = Scoring.score(%{clean_measured() | secrets: 0})
      assert r.unmeasured == []
    end
  end

  describe "web-only (no repo) domain" do
    test "web dimensions are measured, repo dimensions are not, and the grade is capped" do
      r =
        Scoring.score(%{
          ssl: %{days: 90, expired?: false},
          headers: @all_headers,
          uptime: %{up: true, ratio: 0.9995},
          ports: [80, 443]
        })

      assert r.coverage == Float.round(4 / 6, 4)
      assert r.incomplete?
      assert r.grade == "B"
      assert r.score == 100
    end
  end
end
