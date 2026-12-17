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

defmodule Ravner.Scans.SupplyChecksRegistryTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.SupplyChecks

  @npm ~s({"lockfileVersion": 3, "packages": {
    "node_modules/left-pad": {"version": "1.3.0"},
    "node_modules/ghost": {"version": "0.0.1"}
  }})

  test "registry licences fill npm packages and make the check complete" do
    registry = fn
      "left-pad", "1.3.0" -> {:ok, "MIT"}
    end

    check =
      SupplyChecks.license(
        [
          {"package-lock.json", ~s({"packages": {"node_modules/left-pad": {"version": "1.3.0"}}})}
        ],
        registry: registry
      )

    assert check["summary"]["permissive"] == 1
    assert check["coverage"] == "complete"
    assert check["gaps"] == []
  end

  test "failed registry lookups stay gaps and are summarised once" do
    registry = fn _, _ -> {:error, "npm registry returned 503"} end

    check = SupplyChecks.license([{"package-lock.json", @npm}], registry: registry)

    assert check["coverage"] == "partial"
    assert check["summary"]["missing"] == 2
    assert Enum.any?(check["gaps"], &(&1 =~ "2 npm licence lookup(s) failed"))
    refute Enum.any?(check["gaps"], &(&1 =~ "does not record licences"))
  end

  test "without a registry the npm file gap is reported as before" do
    check = SupplyChecks.license([{"package-lock.json", @npm}])

    assert check["coverage"] == "partial"

    assert Enum.any?(
             check["gaps"],
             &(&1 =~ "package-lock.json: lockfile does not record licences")
           )
  end
end
