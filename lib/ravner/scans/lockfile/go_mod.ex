defmodule Ravner.Scans.Lockfile.GoMod do
  @moduledoc """
  Parser for Go modules: `go.mod`, optionally combined with the output of
  `go mod graph` for the full dependency graph.

  `go.mod` lists the selected requirements and marks indirect ones with
  `// indirect`. It does not say which requirement pulls in which, so on its own
  the graph has no edges and only direct requirements are roots. Passing the
  `go mod graph` output (lines `from to`; the main module has no version) adds
  every edge, so transitive paths are available.

  `go mod graph` also prints the versions each module *asks for*, which are not
  always the selected ones. Those extra versions are kept as nodes and counted
  in `limitations`, so nothing is dropped. The `go` and `toolchain` lines are
  toolchain pseudo-modules, not dependencies, and are excluded (also noted).

  Go has no development scope, so every requirement is `production`.
  `replace` and `exclude` directives are not applied (noted in `limitations`).
  """

  alias Ravner.Scans.Lockfile.Graph

  @pseudo_modules ~w(go toolchain)

  @doc "Parses `go.mod` content. `graph_text` is the optional `go mod graph` output."
  @spec parse(binary(), binary() | nil) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(go_mod, graph_text \\ nil) when is_binary(go_mod) do
    if Regex.match?(~r/^module\s+\S+/m, go_mod) do
      {:ok, build(requires(go_mod), graph_text, Regex.match?(~r/^(replace|exclude)\b/m, go_mod))}
    else
      {:error, "not a go.mod (no module directive)"}
    end
  end

  # ── go.mod ─────────────────────────────────────────────────────────────────

  # Returns [{path, version, indirect?}] from single-line and block require directives.
  defp requires(go_mod) do
    {reqs, _in_block?} =
      go_mod
      |> String.split("\n")
      |> Enum.reduce({[], false}, fn raw, {acc, in_block?} ->
        line = raw |> String.split("//", parts: 2) |> hd() |> String.trim()
        indirect? = String.contains?(raw, "// indirect")

        cond do
          line == "require (" ->
            {acc, true}

          line == ")" and in_block? ->
            {acc, false}

          in_block? ->
            {acc ++ parse_req(line, indirect?), true}

          String.starts_with?(line, "require ") ->
            {acc ++ parse_req(String.replace_prefix(line, "require ", ""), indirect?), false}

          true ->
            {acc, in_block?}
        end
      end)

    reqs
  end

  defp parse_req(line, indirect?) do
    case String.split(line, " ", trim: true) do
      [path, version] -> [{path, version, indirect?}]
      _ -> []
    end
  end

  # ── Graph ──────────────────────────────────────────────────────────────────

  defp build(reqs, graph_text, has_replace?) do
    selected = MapSet.new(reqs, fn {path, version, _} -> Graph.key(path, version) end)

    g =
      Enum.reduce(reqs, Graph.new(), fn {path, version, _ind}, g ->
        {_k, g} = Graph.add_node(g, path, version, :production)
        g
      end)

    # Direct = not marked `// indirect` in go.mod. Depth 0 = required by the main module
    # (roots for the BFS); an indirect requirement can sit at depth 0 when graph output is given.
    direct = MapSet.new(for {path, version, false} <- reqs, do: Graph.key(path, version))

    {g, notes} =
      case graph_text do
        nil ->
          {Enum.reduce(direct, g, &Graph.mark_root(&2, &1)), [no_graph_note()]}

        text ->
          add_graph(g, text, selected)
      end

    g
    |> Graph.calculate_depths()
    |> set_direct(direct)
    |> then(&%{&1 | limitations: &1.limitations ++ notes ++ replace_note(has_replace?)})
  end

  defp set_direct(g, direct) do
    nodes = Map.new(g.nodes, fn {k, n} -> {k, %{n | direct: MapSet.member?(direct, k)}} end)
    %{g | nodes: nodes}
  end

  defp no_graph_note do
    "transitive edges unknown: go.mod has no dependency edges; pass `go mod graph` output for the full graph"
  end

  defp replace_note(true), do: ["replace and exclude directives are not applied"]
  defp replace_note(false), do: []

  # Edges from `go mod graph`. A line without a version on the parent is the main
  # module; its children are direct requirements. Nodes named by the graph but absent
  # from go.mod are added, and counted as unselected versions.
  defp add_graph(g, text, selected) do
    lines =
      text
      |> String.split("\n", trim: true)
      |> Enum.map(&String.split(&1, " ", trim: true))
      |> Enum.filter(&match?([_, _], &1))

    {kept, pseudo} =
      Enum.split_with(lines, fn [from, to] ->
        {fp, _} = split_at(from)
        {tp, _} = split_at(to)
        fp not in @pseudo_modules and tp not in @pseudo_modules
      end)

    g =
      Enum.reduce(kept, g, fn [from, to], g ->
        {from_path, from_ver} = split_at(from)
        {to_path, to_ver} = split_at(to)
        g = ensure(g, to_path, to_ver)

        if from_ver == nil do
          Graph.mark_root(g, Graph.key(to_path, to_ver))
        else
          g
          |> ensure(from_path, from_ver)
          |> Graph.add_edge(Graph.key(from_path, from_ver), Graph.key(to_path, to_ver))
        end
      end)

    unselected =
      g.nodes
      |> Map.keys()
      |> Enum.count(&(not MapSet.member?(selected, &1)))

    notes =
      [
        unselected > 0 &&
          "#{unselected} module versions in go mod graph are not the selected versions; kept as unselected nodes",
        pseudo != [] &&
          "go and toolchain pseudo-modules excluded from the graph (#{length(pseudo)} lines)"
      ]
      |> Enum.filter(& &1)

    {g, notes}
  end

  defp ensure(g, path, version) do
    {_k, g} = Graph.add_node(g, path, version, :production)
    g
  end

  defp split_at(ref) do
    case String.split(ref, "@", parts: 2) do
      [path, version] -> {path, version}
      [path] -> {path, nil}
    end
  end
end
