defmodule Ravner.Scans.SupplyChecksTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.SupplyChecks

  @composer ~s({"packages": [
    {"name": "vendor/mit-lib", "version": "v1.0.0", "license": ["MIT"]},
    {"name": "vendor/gpl-lib", "version": "2.0.0", "license": ["GPL-3.0-only"]}
  ]})

  @npm ~s({"lockfileVersion": 3, "packages": {
    "": {"name": "app"},
    "node_modules/left-pad": {"version": "1.3.0"}
  }})

  test "composer licences are classified and a copyleft one is listed" do
    check = SupplyChecks.license([{"composer.lock", @composer}])

    assert check["summary"]["permissive"] == 1
    assert check["summary"]["copyleft"] == 1
    assert [%{"name" => "vendor/gpl-lib", "category" => "copyleft"}] = check["findings"]
    # A copyleft licence is a classified finding, not a gap: the input was fully read.
    assert check["coverage"] == "complete"
    assert check["gaps"] == []
  end

  test "npm packages without a licence make the check partial, never complete" do
    check = SupplyChecks.license([{"package-lock.json", @npm}])

    assert check["summary"]["missing"] == 1
    assert check["coverage"] == "partial"
    assert Enum.any?(check["gaps"], &(&1 =~ "package-lock.json"))
  end

  test "a lockfile that cannot be decoded is a gap, not an empty clean result" do
    check = SupplyChecks.license([{"composer.lock", "{not json"}])

    assert check["coverage"] == "partial"
    assert Enum.any?(check["gaps"], &(&1 =~ "could not be decoded"))
  end

  test "IaC reports findings with their file and rule" do
    dockerfile = "FROM alpine:latest\nCMD [\"sh\"]\n"
    check = SupplyChecks.iac([{"Dockerfile", dockerfile}], [])

    assert check["files"] == ["Dockerfile"]

    assert Enum.any?(
             check["issues"],
             &(&1["rule"] == "DOCKER-002" and &1["file"] == "Dockerfile")
           )
  end

  test "IaC is partial while discovery gaps remain" do
    check = SupplyChecks.iac([], ["GitHub Actions workflows: not discovered"])

    assert check["coverage"] == "partial"
    assert check["issues"] == []
  end

  test "build keeps licence and IaC separate" do
    result = SupplyChecks.build([{"composer.lock", @composer}], [], [])

    assert Map.keys(result) |> Enum.sort() == ["iac", "license"]
    assert result["iac"]["coverage"] == "complete"
  end
end
