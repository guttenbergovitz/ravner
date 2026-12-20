defmodule RavnerWeb.DomainLive.RepoScanMessageTest do
  use ExUnit.Case, async: true

  alias RavnerWeb.DomainLive.RepoScanMessage

  defp result(status, vulns \\ []),
    do: %{repository: %{scan_status: status}, vulnerabilities: vulns}

  test "a clean scan is the only result described as clean" do
    assert {:info, msg} = RepoScanMessage.for_results([result("clean")])
    assert msg =~ "(Clean)"
  end

  test "an unverified scan is a warning and never clean" do
    assert {:warning, msg} = RepoScanMessage.for_results([result("unverified")])
    refute msg =~ "Clean"
    assert msg =~ "not complete"
  end

  test "an incomplete scan with known CVEs reports them and is not clean" do
    assert {:warning, msg} = RepoScanMessage.for_results([result("incomplete", [%{}, %{}])])
    assert msg =~ "2 known vulnerabilities"
    refute msg =~ "Clean"
  end

  test "a failed repository scan is an error" do
    assert {:error, msg} = RepoScanMessage.for_results([%{repository: %{}, error: "boom"}])
    assert msg =~ "1 of 1 repository scans failed"
  end

  test "a vulnerable scan reports the count" do
    assert {:warning, msg} = RepoScanMessage.for_results([result("vulnerable", [%{}, %{}, %{}])])
    assert msg =~ "3 dependency vulnerabilities"
  end

  test "one unverified repo among clean ones is not reported clean" do
    assert {:warning, msg} =
             RepoScanMessage.for_results([result("clean"), result("unverified")])

    refute msg =~ "Clean"
  end

  test "legacy scanned status with no vulnerabilities is clean" do
    assert {:info, _} = RepoScanMessage.for_results([result("scanned")])
  end
end
