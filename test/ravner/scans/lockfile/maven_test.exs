defmodule Ravner.Scans.Lockfile.MavenTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Graph, Maven}

  @dir "test/fixtures/lockfiles/maven"

  defp read(path), do: File.read!(Path.join(@dir, path))

  defp by_name(%Graph{nodes: nodes}, name) do
    nodes |> Map.values() |> Enum.filter(&(&1.name == name))
  end

  describe "single POM (atnp Java fixture)" do
    setup do
      {:ok, g} = Maven.parse(read("pom.xml"))
      {:ok, graph: g}
    end

    test "direct dependencies are nodes and roots", %{graph: g} do
      assert map_size(g.nodes) == 3
      assert Enum.all?(Map.values(g.nodes), & &1.direct)
    end

    test "${property} is interpolated from the POM's own properties", %{graph: g} do
      assert (by_name(g, "org.apache.logging.log4j:log4j-core") |> hd()).version == "2.14.1"
    end

    test "test scope is development", %{graph: g} do
      assert (by_name(g, "junit:junit") |> hd()).type == :development
      assert (by_name(g, "org.springframework:spring-core") |> hd()).type == :production
    end

    test "states that it is a partial manifest, with no edges", %{graph: g} do
      assert Enum.all?(Map.values(g.nodes), &(&1.children == []))
      assert Enum.any?(g.limitations, &(&1 =~ "manifest"))
      assert g.unresolved == []
    end
  end

  describe "parent POM inheritance" do
    setup do
      {:ok, g} = Maven.parse(read("child/pom.xml"), [read("parent/pom.xml")])
      {:ok, graph: g}
    end

    test "version comes from the parent's dependencyManagement", %{graph: g} do
      assert (by_name(g, "com.fasterxml.jackson.core:jackson-databind") |> hd()).version ==
               "2.13.0"
    end

    test "a property defined only in the parent is interpolated", %{graph: g} do
      assert (by_name(g, "org.apache.logging.log4j:log4j-core") |> hd()).version == "2.17.1"
    end

    test "a version managed nowhere in the provided POMs is unresolved, not dropped", %{graph: g} do
      assert [%{package: "org.external:from-bom", reason: reason}] = g.unresolved
      assert reason =~ "external parent or BOM"
      assert by_name(g, "org.external:from-bom") == []
    end

    test "without the parent, managed versions are missing and reported" do
      {:ok, g} = Maven.parse(read("child/pom.xml"), [])

      assert Enum.any?(
               g.unresolved,
               &(&1.package == "com.fasterxml.jackson.core:jackson-databind")
             )
    end
  end

  describe "robustness" do
    test "a non-POM document is rejected" do
      assert {:error, _} = Maven.parse("<html></html>")
    end

    test "malformed XML is rejected, not crashing" do
      assert {:error, _} = Maven.parse("<project><dependencies>")
    end

    test "an undefined property is reported as unresolved" do
      pom = """
      <project>
        <groupId>g</groupId>
        <artifactId>a</artifactId>
        <version>1</version>
        <dependencies>
          <dependency>
            <groupId>x</groupId>
            <artifactId>y</artifactId>
            <version>${nope.version}</version>
          </dependency>
        </dependencies>
      </project>
      """

      {:ok, g} = Maven.parse(pom)
      assert [%{package: "x:y", reason: reason}] = g.unresolved
      assert reason =~ "not defined"
    end
  end
end
