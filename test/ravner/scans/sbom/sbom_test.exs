defmodule Ravner.Scans.Sbom.SbomTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.Graph
  alias Ravner.Scans.Sbom.{CycloneDx, Model, Spdx}

  @meta %{name: "my-app", version: "1.0.0"}
  @ts "2026-12-18T10:00:00Z"
  @ns "https://example.test/x"

  # app -> express -> body-parser -> express (cycle); app -> jest (dev)
  defp graph do
    Graph.new()
    |> Graph.add_node("express", "4.18.2", :production)
    |> elem(1)
    |> Graph.add_node("body-parser", "1.20.1", :production)
    |> elem(1)
    |> Graph.add_node("jest", "29.0.0", :development)
    |> elem(1)
    |> Graph.add_edge("express@4.18.2", "body-parser@1.20.1")
    |> Graph.add_edge("body-parser@1.20.1", "express@4.18.2")
    |> Graph.mark_root("express@4.18.2")
    |> Graph.mark_root("jest@29.0.0")
    |> Graph.calculate_depths()
  end

  defp model do
    Model.from_graph(graph(), "npm",
      licenses: %{
        "express@4.18.2" => "MIT",
        "body-parser@1.20.1" => "MIT OR GPL-3.0-only"
      }
    )
  end

  describe "Model" do
    test "components sorted by purl, scope from dev type, roots and edges resolved" do
      m = model()

      assert Enum.map(m.components, & &1.purl) == [
               "pkg:npm/body-parser@1.20.1",
               "pkg:npm/express@4.18.2",
               "pkg:npm/jest@29.0.0"
             ]

      by = Map.new(m.components, &{&1.name, &1})
      assert by["jest"].scope == "excluded"
      assert by["express"].scope == "required"
      assert by["body-parser"].depends_on == ["pkg:npm/express@4.18.2"]
      assert m.root_purls == ["pkg:npm/express@4.18.2", "pkg:npm/jest@29.0.0"]
    end

    test "license_expression keeps recognisable expressions and drops unknown ones" do
      assert Model.license_expression("MIT") == "MIT"
      assert Model.license_expression("MIT OR GPL-3.0-only") == "MIT OR GPL-3.0-only"
      assert Model.license_expression("Custom Proprietary") == nil
      assert Model.license_expression(nil) == nil
    end
  end

  describe "CycloneDx" do
    test "structure: 1.5, components with scope and licenses" do
      bom = CycloneDx.build(@meta, model(), serial_number: "urn:uuid:fixed", timestamp: @ts)

      assert bom["bomFormat"] == "CycloneDX"
      assert bom["specVersion"] == "1.5"
      assert bom["serialNumber"] == "urn:uuid:fixed"
      assert bom["metadata"]["timestamp"] == @ts

      comps = Map.new(bom["components"], &{&1["name"], &1})
      assert comps["jest"]["scope"] == "excluded"
      assert comps["express"]["licenses"] == [%{"license" => %{"id" => "MIT"}}]
      assert comps["body-parser"]["licenses"] == [%{"expression" => "MIT OR GPL-3.0-only"}]
      refute Map.has_key?(comps["jest"], "licenses")
    end

    test "every component appears in dependencies, leaves with an empty list" do
      bom = CycloneDx.build(@meta, model(), serial_number: "urn:uuid:x", timestamp: @ts)
      refs = Enum.map(bom["dependencies"], & &1["ref"])

      for c <- bom["components"], do: assert(c["bom-ref"] in refs)

      jest = Enum.find(bom["dependencies"], &(&1["ref"] == "pkg:npm/jest@29.0.0"))
      assert jest["dependsOn"] == []

      root = Enum.find(bom["dependencies"], &(&1["ref"] == "pkg:generic/my-app@1.0.0"))
      assert root["dependsOn"] == ["pkg:npm/express@4.18.2", "pkg:npm/jest@29.0.0"]
    end

    test "cycle is represented in both directions" do
      bom = CycloneDx.build(@meta, model(), serial_number: "urn:uuid:x", timestamp: @ts)

      express = Enum.find(bom["dependencies"], &(&1["ref"] == "pkg:npm/express@4.18.2"))
      assert express["dependsOn"] == ["pkg:npm/body-parser@1.20.1"]

      body = Enum.find(bom["dependencies"], &(&1["ref"] == "pkg:npm/body-parser@1.20.1"))
      assert body["dependsOn"] == ["pkg:npm/express@4.18.2"]
    end

    test "is deterministic for fixed serial and timestamp" do
      a = CycloneDx.encode(@meta, model(), serial_number: "urn:uuid:x", timestamp: @ts)
      b = CycloneDx.encode(@meta, model(), serial_number: "urn:uuid:x", timestamp: @ts)
      assert a == b
    end
  end

  describe "Spdx" do
    test "document header and DESCRIBES relationship" do
      doc = Spdx.build(@meta, model(), namespace: @ns, created: @ts)

      assert doc["spdxVersion"] == "SPDX-2.3"
      assert doc["dataLicense"] == "CC0-1.0"
      assert doc["SPDXID"] == "SPDXRef-DOCUMENT"

      assert Enum.any?(
               doc["relationships"],
               &(&1["spdxElementId"] == "SPDXRef-DOCUMENT" and
                   &1["relationshipType"] == "DESCRIBES")
             )
    end

    test "SPDXIDs use valid characters and are unique" do
      doc = Spdx.build(@meta, model(), namespace: @ns, created: @ts)
      ids = Enum.map(doc["packages"], & &1["SPDXID"])

      assert ids == Enum.uniq(ids)

      for id <- ids, do: assert(Regex.match?(~r/\ASPDXRef-[A-Za-z0-9.\-]+\z/, id), id)
    end

    test "same name, different versions get different SPDXIDs" do
      assert Spdx.spdx_id("lib", "pkg:npm/lib@1.0.0") != Spdx.spdx_id("lib", "pkg:npm/lib@2.0.0")
    end

    test "licenseDeclared is the expression or NOASSERTION" do
      doc = Spdx.build(@meta, model(), namespace: @ns, created: @ts)
      by = Map.new(doc["packages"], &{&1["name"], &1["licenseDeclared"]})

      assert by["express"] == "MIT"
      assert by["body-parser"] == "MIT OR GPL-3.0-only"
      assert by["jest"] == "NOASSERTION"
    end

    test "DEPENDS_ON follows the graph, cycle included" do
      doc = Spdx.build(@meta, model(), namespace: @ns, created: @ts)
      id = fn name -> Enum.find(doc["packages"], &(&1["name"] == name))["SPDXID"] end

      assert Enum.any?(
               doc["relationships"],
               &(&1["spdxElementId"] == id.("body-parser") and
                   &1["relationshipType"] == "DEPENDS_ON" and
                   &1["relatedSpdxElement"] == id.("express"))
             )

      assert Enum.any?(
               doc["relationships"],
               &(&1["spdxElementId"] == id.("express") and
                   &1["relationshipType"] == "DEPENDS_ON" and
                   &1["relatedSpdxElement"] == id.("body-parser"))
             )
    end
  end
end
