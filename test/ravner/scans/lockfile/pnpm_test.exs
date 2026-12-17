defmodule Ravner.Scans.Lockfile.PnpmTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Graph, Pnpm}

  @fixture "test/fixtures/lockfiles/pnpm/pnpm-lock.yaml"

  defp parse!(yaml) do
    {:ok, graph} = Pnpm.parse(yaml)
    graph
  end

  defp by_name(%Graph{nodes: nodes}, name) do
    nodes |> Map.values() |> Enum.filter(&(&1.name == name))
  end

  describe "pnpm v9 (real lockfile from pnpm 10.12.1, test-project manifest)" do
    setup do
      {:ok, graph: parse!(File.read!(@fixture))}
    end

    test "every locked package becomes a node (pnpm reports 145 resolved)", %{graph: g} do
      assert map_size(g.nodes) == 145
    end

    test "importer dependencies are direct, devDependencies are development", %{graph: g} do
      express = by_name(g, "express") |> hd()
      mocha = by_name(g, "mocha") |> hd()

      assert express.direct
      assert express.type == :production
      assert mocha.direct
      assert mocha.type == :development
    end

    test "edges come from snapshots, so transitive packages are attributed", %{graph: g} do
      express = by_name(g, "express") |> hd()
      body_parser = by_name(g, "body-parser") |> hd()

      assert Graph.key("body-parser", body_parser.version) in express.children
      assert body_parser.depth == 1
      assert body_parser.parents != []
    end

    test "every non-root package is reachable from a root (no orphans)", %{graph: g} do
      orphans =
        g.nodes
        |> Map.values()
        |> Enum.reject(&(&1.direct or &1.parents != []))

      assert orphans == []
    end

    test "a real pnpm lockfile produces no unresolved entries", %{graph: g} do
      assert g.unresolved == []
    end

    test "limitations state the peer dependency gap", %{graph: g} do
      assert Enum.any?(g.limitations, &(&1 =~ "peerDependencies"))
    end
  end

  describe "pnpm v6-v8 layout (edges inside packages, dev flag present)" do
    test "reads edges from packages and dev flag" do
      yaml = """
      lockfileVersion: '6.0'
      dependencies:
        react-dom:
          specifier: 18.2.0
          version: 18.2.0_react@18.2.0
      devDependencies:
        '@types/react':
          specifier: 18.2.66
          version: 18.2.66
      packages:
        /react-dom@18.2.0_react@18.2.0:
          dev: false
          dependencies:
            react: 18.2.0
            scheduler: 0.23.0
        /react@18.2.0:
          dev: false
        /scheduler@0.23.0:
          dev: false
        /@types/react@18.2.66:
          dev: true
      """

      g = parse!(yaml)

      assert g.nodes["react-dom@18.2.0"].direct
      assert g.nodes["@types/react@18.2.66"].type == :development
      assert g.nodes["react-dom@18.2.0"].children == ["react@18.2.0", "scheduler@0.23.0"]
      assert g.nodes["scheduler@0.23.0"].depth == 1
    end
  end

  describe "robustness" do
    test "a dependency missing from the lockfile is reported, not dropped" do
      yaml = """
      lockfileVersion: '9.0'
      importers:
        .:
          dependencies:
            left:
              specifier: 1.0.0
              version: 1.0.0
      packages:
        left@1.0.0:
          resolution: {}
      snapshots:
        left@1.0.0:
          dependencies:
            ghost: 9.9.9
      """

      g = parse!(yaml)

      assert [%{package: "ghost"}] = g.unresolved
    end

    test "cycles terminate and keep minimum depth" do
      yaml = """
      lockfileVersion: '9.0'
      importers:
        .:
          dependencies:
            a:
              specifier: 1.0.0
              version: 1.0.0
      packages:
        a@1.0.0: {}
        b@1.0.0: {}
      snapshots:
        a@1.0.0:
          dependencies:
            b: 1.0.0
        b@1.0.0:
          dependencies:
            a: 1.0.0
      """

      g = parse!(yaml)

      assert g.nodes["a@1.0.0"].depth == 0
      assert g.nodes["b@1.0.0"].depth == 1
      assert Enum.any?(g.limitations, &(&1 =~ "dependency cycle among 2 packages"))
    end

    test "invalid YAML is rejected" do
      assert {:error, _} = Pnpm.parse("::: not yaml [")
    end
  end
end
