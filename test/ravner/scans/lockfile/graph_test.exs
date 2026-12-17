defmodule Ravner.Scans.Lockfile.GraphTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.Graph

  # Builds a graph from {name, version} nodes, [{parent, child}] edges and root keys.
  defp build(nodes, edges, roots) do
    g =
      Enum.reduce(nodes, Graph.new(), fn {n, v}, g ->
        {_k, g} = Graph.add_node(g, n, v, :production)
        g
      end)

    g = Enum.reduce(edges, g, fn {p, c}, g -> Graph.add_edge(g, p, c) end)
    g = Enum.reduce(roots, g, &Graph.mark_root(&2, &1))
    Graph.calculate_depths(g)
  end

  describe "cycles" do
    test "acyclic graph has none" do
      g = build([{"a", "1"}, {"b", "1"}, {"c", "1"}], [{"a@1", "b@1"}, {"b@1", "c@1"}], ["a@1"])
      assert Graph.cycles(g) == []
    end

    test "two-node cycle is found" do
      g = build([{"a", "1"}, {"b", "1"}], [{"a@1", "b@1"}, {"b@1", "a@1"}], ["a@1"])
      assert Graph.cycles(g) == [["a@1", "b@1"]]
    end

    test "self-loop is found" do
      g = build([{"a", "1"}], [{"a@1", "a@1"}], ["a@1"])
      assert Graph.cycles(g) == [["a@1"]]
    end

    test "two separate cycles are both reported" do
      nodes = for n <- ~w(a b c d), do: {n, "1"}

      g =
        build(
          nodes,
          [{"a@1", "b@1"}, {"b@1", "a@1"}, {"c@1", "d@1"}, {"d@1", "c@1"}, {"a@1", "c@1"}],
          ["a@1"]
        )

      assert Enum.sort(Graph.cycles(g)) == [["a@1", "b@1"], ["c@1", "d@1"]]
    end

    test "cycle depths terminate and keep the minimum" do
      g =
        build(
          [{"a", "1"}, {"b", "1"}, {"c", "1"}],
          [{"a@1", "b@1"}, {"b@1", "c@1"}, {"c@1", "b@1"}],
          ["a@1"]
        )

      assert g.nodes["c@1"].depth == 2
    end

    test "note_cycles adds one limitation per cycle" do
      g = build([{"a", "1"}, {"b", "1"}], [{"a@1", "b@1"}, {"b@1", "a@1"}], ["a@1"])
      g = Graph.note_cycles(g)
      assert [note] = g.limitations
      assert note =~ "dependency cycle among 2 packages"
    end

    test "note_cycles adds nothing for an acyclic graph" do
      g = build([{"a", "1"}], [], ["a@1"]) |> Graph.note_cycles()
      assert g.limitations == []
    end
  end

  describe "shortest_path" do
    test "a root is its own path" do
      g = build([{"a", "1"}], [], ["a@1"])
      assert Graph.shortest_path(g, "a@1") == ["a@1"]
    end

    test "transitive package: root to package" do
      g =
        build(
          [{"app", "1"}, {"mid", "1"}, {"leaf", "1"}],
          [{"app@1", "mid@1"}, {"mid@1", "leaf@1"}],
          ["app@1"]
        )

      assert Graph.shortest_path(g, "leaf@1") == ["app@1", "mid@1", "leaf@1"]
    end

    test "picks the shortest of several paths, not the first parent" do
      # long: app -> x -> y -> leaf ; short: app -> leaf. Parent order puts y first.
      g =
        build(
          [{"app", "1"}, {"x", "1"}, {"y", "1"}, {"leaf", "1"}],
          [{"app@1", "x@1"}, {"x@1", "y@1"}, {"y@1", "leaf@1"}, {"app@1", "leaf@1"}],
          ["app@1"]
        )

      assert Graph.shortest_path(g, "leaf@1") == ["app@1", "leaf@1"]
    end

    test "unreachable from the roots gives nil" do
      g = build([{"a", "1"}, {"orphan", "1"}], [], ["a@1"])
      assert Graph.shortest_path(g, "orphan@1") == nil
    end

    test "terminates on a cycle" do
      g = build([{"a", "1"}, {"b", "1"}], [{"a@1", "b@1"}, {"b@1", "a@1"}], ["a@1"])
      assert Graph.shortest_path(g, "b@1") == ["a@1", "b@1"]
    end
  end

  describe "all_paths" do
    test "lists every simple path, cycles do not loop" do
      g =
        build(
          [{"app", "1"}, {"x", "1"}, {"y", "1"}, {"leaf", "1"}],
          [
            {"app@1", "x@1"},
            {"app@1", "leaf@1"},
            {"x@1", "y@1"},
            {"y@1", "leaf@1"},
            {"y@1", "x@1"}
          ],
          ["app@1"]
        )

      {paths, truncated?} = Graph.all_paths(g, "leaf@1")
      assert Enum.sort(paths) == [["app@1", "leaf@1"], ["app@1", "x@1", "y@1", "leaf@1"]]
      refute truncated?
    end

    test "limit caps the number of paths and says so" do
      # app -> (a|b|c) -> leaf : three paths
      g =
        build(
          [{"app", "1"}, {"a", "1"}, {"b", "1"}, {"c", "1"}, {"leaf", "1"}],
          [
            {"app@1", "a@1"},
            {"app@1", "b@1"},
            {"app@1", "c@1"},
            {"a@1", "leaf@1"},
            {"b@1", "leaf@1"},
            {"c@1", "leaf@1"}
          ],
          ["app@1"]
        )

      {paths, truncated?} = Graph.all_paths(g, "leaf@1", 2)
      assert length(paths) == 2
      assert truncated?
    end
  end
end
