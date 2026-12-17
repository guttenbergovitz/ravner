defmodule Ravner.Scans.Lockfile.GoModTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Graph, GoMod}

  @dir "test/fixtures/lockfiles/go"

  defp by_path(%Graph{nodes: nodes}, path) do
    nodes |> Map.values() |> Enum.filter(&(&1.name == path))
  end

  describe "go.mod only (no graph output)" do
    setup do
      {:ok, graph} = GoMod.parse(File.read!(Path.join(@dir, "go.mod")))
      {:ok, graph: graph}
    end

    test "every requirement is a node, all production", %{graph: g} do
      assert map_size(g.nodes) == 4
      assert Enum.all?(Map.values(g.nodes), &(&1.type == :production))
    end

    test "only non-indirect requirements are direct", %{graph: g} do
      gin = by_path(g, "github.com/gin-gonic/gin") |> hd()
      fasthttp = by_path(g, "github.com/valyala/fasthttp") |> hd()

      assert gin.direct
      refute fasthttp.direct
    end

    test "no edges, and the limitation says so", %{graph: g} do
      assert Enum.all?(Map.values(g.nodes), &(&1.children == []))
      assert Enum.any?(g.limitations, &(&1 =~ "pass `go mod graph`"))
    end
  end

  describe "go.mod with go mod graph output (real go 1.24 output)" do
    setup do
      {:ok, graph} =
        GoMod.parse(
          File.read!(Path.join(@dir, "go.mod")),
          File.read!(Path.join(@dir, "graph.txt"))
        )

      {:ok, graph: graph}
    end

    test "edges exist, transitive packages are attributed", %{graph: g} do
      gin = by_path(g, "github.com/gin-gonic/gin") |> hd()
      sse = by_path(g, "github.com/gin-contrib/sse") |> hd()

      assert Graph.key("github.com/gin-contrib/sse", "v0.1.0") in gin.children
      assert sse.depth == 1
      assert sse.parents != []
    end

    test "direct flag still follows go.mod, not the main module's requirement list", %{graph: g} do
      fasthttp = by_path(g, "github.com/valyala/fasthttp") |> hd()
      refute fasthttp.direct
    end

    test "toolchain pseudo-modules are not nodes", %{graph: g} do
      refute Enum.any?(Map.values(g.nodes), &(&1.name in ["go", "toolchain"]))
      assert Enum.any?(g.limitations, &(&1 =~ "pseudo-modules"))
    end

    test "versions requested by the graph but not selected are kept and counted", %{graph: g} do
      assert Enum.any?(g.limitations, &(&1 =~ "not the selected versions"))
      graph_text = File.read!(Path.join(@dir, "graph.txt"))

      distinct =
        ~r{golang\.org/x/crypto@(\S+)}
        |> Regex.scan(graph_text, capture: :all_but_first)
        |> List.flatten()
        |> Enum.uniq()
        |> length()

      # Graph versions plus the go.mod-selected version, which the graph output
      # does not repeat for this fixture (go.mod pins 20201221, the graph requests 20210513).
      assert by_path(g, "golang.org/x/crypto") |> length() == distinct + 1
      assert distinct > 1
    end

    test "no unresolved entries", %{graph: g} do
      assert g.unresolved == []
    end
  end

  describe "robustness" do
    test "content without a module directive is rejected" do
      assert {:error, _} = GoMod.parse("require github.com/x/y v1.0.0\n")
    end

    test "a block with no requirements is a valid empty graph" do
      {:ok, g} = GoMod.parse("module example.com/empty\n\ngo 1.24\n")
      assert g.nodes == %{}
    end

    test "replace directives are noted, not applied" do
      {:ok, g} =
        GoMod.parse("""
        module example.com/app

        require github.com/x/y v1.0.0

        replace github.com/x/y => ../y
        """)

      assert Enum.any?(g.limitations, &(&1 =~ "replace and exclude"))
    end
  end
end
