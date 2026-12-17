defmodule Ravner.Scans.Lockfile.YarnTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Graph, Yarn}

  @base "test/fixtures/lockfiles/yarn"

  defp load(dir) do
    lock = File.read!(Path.join([@base, dir, "yarn.lock"]))
    manifest = Path.join([@base, dir, "package.json"]) |> File.read!() |> Jason.decode!()
    {:ok, graph} = Yarn.parse(lock, manifest)
    graph
  end

  defp by_name(%Graph{nodes: nodes}, name) do
    nodes |> Map.values() |> Enum.filter(&(&1.name == name))
  end

  describe "classic, pinned (test-project fixture, 6 packages)" do
    setup do
      {:ok, graph: load("classic")}
    end

    test "every locked package is a node", %{graph: g} do
      assert map_size(g.nodes) == 6
    end

    test "manifest dependencies are direct, devDependencies are development", %{graph: g} do
      assert by_name(g, "express") |> hd() |> Map.get(:direct)
      assert by_name(g, "lodash") |> hd() |> Map.get(:direct)

      mocha = by_name(g, "mocha") |> hd()
      assert mocha.direct
      assert mocha.type == :development
    end

    test "transitive packages are attributed through express", %{graph: g} do
      express = by_name(g, "express") |> hd()
      qs = by_name(g, "qs") |> hd()

      assert Graph.key("qs", "6.11.0") in express.children
      refute qs.direct
      assert qs.depth == 1
      assert qs.parents != []
    end

    test "no unresolved or ambiguous entries", %{graph: g} do
      assert g.unresolved == []
      assert g.ambiguous == []
    end

    test "limitations name the peer gap", %{graph: g} do
      assert Enum.any?(g.limitations, &(&1 =~ "peerDependencies"))
    end
  end

  describe "classic, range specifiers (yarn 1.22.22 generated, 138 packages)" do
    setup do
      {:ok, graph: load("classic-ranges")}
    end

    test "every locked package becomes a node", %{graph: g} do
      assert map_size(g.nodes) == 138
    end

    test "range references resolve through the lockfile's own specifiers", %{graph: g} do
      # express is locked as "express@^4.18.2"; the manifest ref matches that header.
      express = by_name(g, "express") |> hd()
      assert express.direct
      assert express.children != []
    end

    test "every package is reachable from a root", %{graph: g} do
      orphans = g.nodes |> Map.values() |> Enum.reject(&(&1.direct or &1.parents != []))
      assert orphans == []
    end

    test "no unresolved references", %{graph: g} do
      assert g.unresolved == []
    end
  end

  describe "berry (yarn 4.5.0 generated, lockfile v8)" do
    setup do
      {:ok, graph: load("berry")}
    end

    test "berry package entries are parsed, __metadata and workspace entry excluded", %{graph: g} do
      refute Enum.any?(Map.values(g.nodes), &(&1.name == "fx"))
      refute Enum.any?(Map.keys(g.nodes), &String.starts_with?(&1, "__"))
      assert map_size(g.nodes) > 100
    end

    test "npm: prefixed references resolve and edges exist", %{graph: g} do
      express = by_name(g, "express") |> hd()
      assert express.direct
      assert express.children != []
      assert g.unresolved == []
    end

    test "manifest devDependencies are development in berry", %{graph: g} do
      mocha = by_name(g, "mocha") |> hd()
      assert mocha.direct
      assert mocha.type == :development
    end

    test "every package is reachable from a root", %{graph: g} do
      orphans = g.nodes |> Map.values() |> Enum.reject(&(&1.direct or &1.parents != []))
      assert orphans == []
    end
  end

  describe "without package.json" do
    test "classic infers direct from unreferenced packages and says so" do
      lock = File.read!(Path.join([@base, "classic", "yarn.lock"]))
      {:ok, g} = Yarn.parse(lock, nil)

      express = by_name(g, "express") |> hd()
      qs = by_name(g, "qs") |> hd()
      assert express.direct
      refute qs.direct
      assert Enum.any?(g.limitations, &(&1 =~ "inferred"))
    end
  end

  describe "robustness" do
    test "a reference to a package missing from the lockfile is reported, not dropped" do
      lock = """
      # yarn lockfile v1


      left@^1.0.0:
        version "1.0.0"
        dependencies:
          ghost "9.9.9"
      """

      {:ok, g} = Yarn.parse(lock, nil)
      assert [%{package: "ghost"}] = g.unresolved
    end

    test "a name locked at two versions without an exact match is ambiguous, not silent" do
      lock = """
      a@^1.0.0:
        version "1.0.0"

      a@^2.0.0:
        version "2.0.0"

      top@^1.0.0:
        version "1.0.0"
        dependencies:
          a "^3.0.0"
      """

      {:ok, g} = Yarn.parse(lock, nil)
      assert [%{dependency: "a", candidates: [_, _]}] = g.ambiguous
    end

    test "cycles terminate and keep minimum depth" do
      lock = """
      a@^1.0.0:
        version "1.0.0"
        dependencies:
          b "^1.0.0"

      b@^1.0.0:
        version "1.0.0"
        dependencies:
          a "^1.0.0"
      """

      manifest = %{"dependencies" => %{"a" => "^1.0.0"}}
      {:ok, g} = Yarn.parse(lock, manifest)

      assert g.nodes["a@1.0.0"].depth == 0
      assert g.nodes["b@1.0.0"].depth == 1
      assert Enum.any?(g.limitations, &(&1 =~ "dependency cycle among 2 packages"))
    end

    test "content that is not a yarn.lock is rejected" do
      assert {:error, _} = Yarn.parse("just some text\n", nil)
    end
  end
end
