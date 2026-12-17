defmodule Ravner.Scans.Lockfile.Cargo do
  @moduledoc """
  Parser for `Cargo.lock` (format v1-v4). Reads the `[[package]]` entries with
  their `dependencies` arrays, which are multi-line, so each entry is read as a
  block rather than line by line.

  Dependency references are `name`, `name version`, or `name version (source)`.
  A bare name must match exactly one locked version; otherwise it is recorded in
  `ambiguous`. A reference with no locked package is recorded in `unresolved`.

  Workspace packages (no `source`) are the project itself. Their dependencies are
  the direct roots and the workspace packages are not nodes. Without a workspace
  package, packages nothing depends on are treated as direct, which is noted in
  `limitations`.

  `Cargo.lock` has no normal/dev distinction, so every package is `production`
  (noted in `limitations`).
  """

  alias Ravner.Scans.Lockfile.Graph

  @no_dev "Cargo.lock has no normal/dev distinction: all packages are production"

  @doc "Parses `Cargo.lock` content."
  @spec parse(binary()) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(content) when is_binary(content) do
    pkgs =
      content
      |> String.split("[[package]]")
      |> tl_or_empty()
      |> Enum.map(&read_package/1)
      |> Enum.reject(&is_nil/1)

    if pkgs == [] do
      {:error, "not a Cargo.lock (no [[package]] entries)"}
    else
      {:ok, build(pkgs)}
    end
  end

  defp tl_or_empty([_ | rest]), do: rest
  defp tl_or_empty([]), do: []

  defp read_package(block) do
    with name when is_binary(name) <- field(block, "name"),
         version when is_binary(version) <- field(block, "version") do
      %{
        name: name,
        version: version,
        workspace?: not Regex.match?(~r/^source = /m, block),
        deps: block |> dep_refs() |> Enum.map(&parse_ref/1)
      }
    else
      _ -> nil
    end
  end

  defp field(block, key) do
    case Regex.run(~r/^#{key} = "([^"]*)"/m, block) do
      [_, value] -> value
      _ -> nil
    end
  end

  defp dep_refs(block) do
    case Regex.run(~r/^dependencies = \[(.*?)\]/ms, block) do
      [_, inner] -> Regex.scan(~r/"([^"]+)"/, inner, capture: :all_but_first) |> List.flatten()
      _ -> []
    end
  end

  # "name", "name version", "name version (source)" -> {name, version | nil}
  defp parse_ref(ref) do
    case String.split(ref, " ", parts: 3) do
      [name] -> {name, nil}
      [name, version | _] -> {name, version}
    end
  end

  defp build(pkgs) do
    {workspace, locked} = Enum.split_with(pkgs, & &1.workspace?)

    {g, keys_by_name} =
      Enum.reduce(locked, {Graph.new(), %{}}, fn p, {g, idx} ->
        {k, g} = Graph.add_node(g, p.name, p.version, :production)
        {g, Map.update(idx, p.name, [k], &[k | &1])}
      end)

    g =
      Enum.reduce(locked, g, fn p, g ->
        parent = Graph.key(p.name, p.version)
        Enum.reduce(p.deps, g, fn ref, g -> link(g, keys_by_name, parent, ref) end)
      end)

    {g, root_note} =
      case workspace do
        [] ->
          {mark_unreferenced(g),
           "direct dependencies inferred from unreferenced packages (no workspace package in Cargo.lock)"}

        ws ->
          g =
            ws
            |> Enum.flat_map(& &1.deps)
            |> Enum.reduce(g, fn ref, g -> mark_root(g, keys_by_name, ref) end)

          {g, "direct dependencies taken from workspace packages"}
      end

    g
    |> Graph.calculate_depths()
    |> then(&%{&1 | limitations: &1.limitations ++ [root_note, @no_dev]})
  end

  defp link(g, keys_by_name, parent, ref) do
    case resolve(keys_by_name, ref) do
      {:ok, child} ->
        Graph.add_edge(g, parent, child)

      {:ambiguous, [first | _] = keys} ->
        g |> flag_ambiguous(parent, ref, keys) |> Graph.add_edge(parent, first)

      :unresolved ->
        record_unresolved(g, ref, "dependency of #{parent} not found in Cargo.lock")
    end
  end

  defp mark_root(g, keys_by_name, ref) do
    case resolve(keys_by_name, ref) do
      {:ok, k} ->
        Graph.mark_root(g, k)

      {:ambiguous, [k | _] = keys} ->
        g |> flag_ambiguous("workspace", ref, keys) |> Graph.mark_root(k)

      :unresolved ->
        record_unresolved(g, ref, "workspace dependency not found in Cargo.lock")
    end
  end

  defp resolve(keys_by_name, {name, version}) do
    keys = Map.get(keys_by_name, name, [])

    case {keys, version} do
      {[], _} -> :unresolved
      {_, nil} -> by_name(keys)
      {_, v} -> if Graph.key(name, v) in keys, do: {:ok, Graph.key(name, v)}, else: :unresolved
    end
  end

  defp by_name([k]), do: {:ok, k}
  defp by_name(keys), do: {:ambiguous, Enum.sort(keys)}

  # Packages no other package depends on (used when there is no workspace package).
  defp mark_unreferenced(g) do
    g.nodes
    |> Enum.filter(fn {_k, n} -> n.parents == [] end)
    |> Enum.reduce(g, fn {k, _}, g -> Graph.mark_root(g, k) end)
  end

  defp flag_ambiguous(g, parent, {name, _}, keys) do
    entry = %{
      parent: parent,
      dependency: name,
      candidates: keys,
      reason: "multiple versions locked"
    }

    %{g | ambiguous: g.ambiguous ++ [entry]}
  end

  defp record_unresolved(g, {name, _}, reason) do
    %{g | unresolved: g.unresolved ++ [%{package: name, reason: reason}]}
  end
end
