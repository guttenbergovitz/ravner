defmodule Ravner.Vulns.OsvSeverityTest do
  use ExUnit.Case, async: true

  alias Ravner.Vulns.Osv

  @vector "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"

  test "reads the CVSS vector from the vulnerability level" do
    vuln = %{"id" => "GHSA-1", "severity" => [%{"type" => "CVSS_V3", "score" => @vector}]}
    finding = Osv.parse_vuln(vuln, {"npm", "x", "1.0.0"})
    assert finding.cvss_score == 9.8
    assert finding.severity == "critical"
  end

  test "reads the CVSS vector from an affected entry when the vulnerability level has none" do
    vuln = %{
      "id" => "GHSA-2",
      "affected" => [
        %{
          "package" => %{"name" => "x"},
          "severity" => [%{"type" => "CVSS_V3", "score" => @vector}]
        }
      ]
    }

    finding = Osv.parse_vuln(vuln, {"hex", "x", "1.0.0"})
    assert finding.cvss_score == 9.8
    assert finding.severity == "critical"
  end
end
