defmodule Ravner.Vulns.CvssTest do
  use ExUnit.Case, async: true

  alias Ravner.Vulns.Cvss

  # Reference scores published with the CVSS 3.x specification and NVD.
  @known [
    {"CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H", 9.8, "critical"},
    {"CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N", 5.3, "medium"},
    {"CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:H/A:H", 10.0, "critical"},
    {"CVSS:3.1/AV:L/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H", 7.8, "high"},
    {"CVSS:3.1/AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N", 6.1, "medium"},
    {"CVSS:3.0/AV:N/AC:L/PR:N/UI:R/S:U/C:H/I:N/A:N", 6.5, "medium"},
    {"CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:N", 0.0, "none"}
  ]

  test "known vectors give the published base score and band" do
    for {vector, score, band} <- @known do
      assert {:ok, ^score, ^band} = Cvss.score(vector), "vector #{vector}"
    end
  end

  test "scope changed raises the score for the same impact" do
    {:ok, unchanged, _} = Cvss.score("CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H")
    {:ok, changed, _} = Cvss.score("CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:C/C:H/I:H/A:H")
    assert changed > unchanged
  end

  test "severity bands" do
    assert Cvss.severity(0.0) == "none"
    assert Cvss.severity(3.9) == "low"
    assert Cvss.severity(4.0) == "medium"
    assert Cvss.severity(6.9) == "medium"
    assert Cvss.severity(7.0) == "high"
    assert Cvss.severity(8.9) == "high"
    assert Cvss.severity(9.0) == "critical"
  end

  test "CVSS v2 and malformed vectors are reported, not guessed" do
    assert {:error, :unsupported_version} = Cvss.score("AV:N/AC:L/Au:N/C:P/I:P/A:P")
    assert {:error, :incomplete_vector} = Cvss.score("CVSS:3.1/AV:N/AC:L")
  end
end
