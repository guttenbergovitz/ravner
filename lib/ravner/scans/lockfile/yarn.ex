defmodule Ravner.Scans.Lockfile.Yarn do
  @moduledoc """
  Parser for `yarn.lock`, classic (v1) and berry (v2+, `__metadata:` block).

  Dependency references are matched against the lockfile's own specifiers
  (`name@^1.2.0` in classic, `name@npm:^1.2.0` in berry). When no specifier
  matches, a pinned version is tried, then the single locked version of the
  name. A name locked at several versions that cannot be matched exactly is
  recorded in `ambiguous`; a reference with no locked package is recorded in
  `unresolved`. Nothing is dropped silently.

  Direct dependencies come from `package.json` when it is supplied, which also
  gives exact production/development classification. Without it, berry reads
  the workspace entry and classic treats packages nothing depends on as direct;
  both cases are noted in `limitations`.

  `dependencies` and `optionalDependencies` are edges; peer dependencies are
  not (noted in `limitations`).

  angry-turnip's `ParseYarnLockGraph` differs on purpose: it matches references
  only by exact name@version (so range references are lost), marks every
  unreferenced name as direct, keeps multi-specifier headers in the name, and
  rejects berry files ("No dependencies found in lock file").
  """

  alias Ravner.Scans.Lockfile.Graph

  @peer_limitation "peerDependencies are not graph edges"

  @doc "Parses `yarn.lock` content. `manifest` is the decoded `package.json`, or nil."
  @spec parse(binary(), map() | nil) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(content, manifest \\ nil) when is_binary(content) do
    format = if String.contains?(content, "\n__metadata:"), do: :berry, else: :classic

    case read_entries(content, format) do
      [] -> {:error, "not a yarn.lock (no package entries found)"}
      entries -> {:ok, build(format, entries, manifest)}
    end
  end

  # ── Reading the file ───────────────────────────────────────────────────────

  # Entry: %{specs: [..], version: nil | str, deps: [{name, ref}], workspace?: bool}
  # `mode` is :deps while inside a dependencies/optionalDependencies block.
  defp read_entries(content, format) do
    {entries, current, _mode} =
      content
      |> String.split("\n")
      |> Enum.reduce({[], nil, :none}, &scan_line(&1, &2, format))

    entries |> close(current) |> Enum.reverse()
  end

  defp scan_line(line, {entries, current, mode}, format) do
    trimmed = String.trim(line)

    cond do
      trimmed == "" or String.starts_with?(trimmed, "#") ->
        {entries, current, mode}

      not String.starts_with?(line, " ") ->
        entries = close(entries, current)
        specs = header_specs(trimmed)

        if Enum.any?(specs, &String.starts_with?(&1, "__")) do
          {entries, nil, :none}
        else
          entry = %{
            specs: specs,
            version: nil,
            deps: [],
            workspace?: Enum.any?(specs, &String.contains?(&1, "@workspace:"))
          }

          {entries, entry, :none}
        end

      current == nil ->
        {entries, nil, :none}

      String.starts_with?(line, "    ") and mode == :deps ->
        {entries, add_dep(current, trimmed, format), mode}

      String.starts_with?(line, "  ") ->
        field = String.trim_leading(line)
        {entries, set_field(current, field, format), next_mode(field)}

      true ->
        {entries, current, mode}
    end
  end

  defp close(entries, nil), do: entries
  defp close(entries, %{version: nil}), do: entries
  defp close(entries, entry), do: [entry | entries]

  defp header_specs(trimmed) do
    trimmed
    |> String.trim_trailing(":")
    |> String.split(",")
    |> Enum.map(&unquote_str/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp set_field(entry, "version " <> v, :classic), do: %{entry | version: unquote_str(v)}
  defp set_field(entry, "version: " <> v, :berry), do: %{entry | version: unquote_str(v)}
  defp set_field(entry, _field, _format), do: entry

  defp next_mode(field) when field in ["dependencies:", "optionalDependencies:"], do: :deps
  defp next_mode(_field), do: :none

  defp add_dep(entry, trimmed, format) do
    sep = if format == :classic, do: " ", else: ": "

    case String.split(trimmed, sep, parts: 2) do
      [name, ref] -> %{entry | deps: entry.deps ++ [{unquote_str(name), unquote_str(ref)}]}
      _ -> entry
    end
  end

  defp unquote_str(s), do: s |> String.trim() |> String.trim("\"")

  # ── Building the graph ─────────────────────────────────────────────────────

  defp build(format, entries, manifest) do
    {real, workspaces} = Enum.split_with(entries, &(not &1.workspace?))

    {g, spec_keys} =
      Enum.reduce(real, {Graph.new(), %{}}, fn entry, {g, sk} ->
        {k, g} = Graph.add_node(g, spec_name(hd(entry.specs)), entry.version, :production)
        {g, Enum.reduce(entry.specs, sk, &Map.put(&2, &1, k))}
      end)

    ctx = %{spec_keys: spec_keys, by_name: by_name(g)}

    g =
      Enum.reduce(real, g, fn entry, g ->
        parent = Graph.key(spec_name(hd(entry.specs)), entry.version)
        Enum.reduce(entry.deps, g, fn {name, ref}, g -> link(g, ctx, parent, name, ref) end)
      end)

    {roots, limitation} = roots(manifest, workspaces, format)

    g
    |> mark_roots(ctx, roots)
    |> Graph.calculate_depths()
    |> then(&%{&1 | limitations: &1.limitations ++ [@peer_limitation | limitation]})
  end

  defp link(g, ctx, parent, name, ref) do
    case resolve(g, ctx, name, ref) do
      {:ok, child} ->
        Graph.add_edge(g, parent, child)

      {:ambiguous, [first | _] = keys} ->
        g |> flag_ambiguous(parent, name, keys) |> Graph.add_edge(parent, first)

      :unresolved ->
        record_unresolved(g, name, "dependency of #{parent} not found in lockfile")
    end
  end

  # Returns {roots, limitations}. Roots are {name, ref, type}; type nil keeps the node type.
  defp roots(manifest, _workspaces, format) when is_map(manifest) do
    prod = pairs(manifest, "dependencies") ++ pairs(manifest, "optionalDependencies")
    dev = pairs(manifest, "devDependencies")

    roots =
      Enum.map(prod, fn {n, r} -> {n, root_ref(r, format), nil} end) ++
        Enum.map(dev, fn {n, r} -> {n, root_ref(r, format), :development} end)

    {roots, []}
  end

  defp roots(_manifest, [ws | _], _format) do
    {Enum.map(ws.deps, fn {n, r} -> {n, r, nil} end),
     [
       "direct dependencies taken from the berry workspace entry (no package.json): dev classification unavailable"
     ]}
  end

  defp roots(_manifest, [], _format) do
    {:infer,
     [
       "direct dependencies inferred from unreferenced packages (no package.json): dev classification unavailable"
     ]}
  end

  defp pairs(map, field), do: map |> Map.get(field, %{}) |> Map.to_list()

  defp root_ref(ref, :berry),
    do: if(String.starts_with?(ref, "npm:"), do: ref, else: "npm:" <> ref)

  defp root_ref(ref, :classic), do: ref

  defp mark_roots(g, _ctx, :infer) do
    g.nodes
    |> Enum.filter(fn {_k, n} -> n.parents == [] end)
    |> Enum.reduce(g, fn {k, _}, g -> Graph.mark_root(g, k) end)
  end

  defp mark_roots(g, ctx, roots) do
    Enum.reduce(roots, g, fn {name, ref, type}, g ->
      case resolve(g, ctx, name, ref) do
        {:ok, k} ->
          Graph.mark_root(g, k, type)

        {:ambiguous, [k | _] = keys} ->
          g |> flag_ambiguous("root", name, keys) |> Graph.mark_root(k, type)

        :unresolved ->
          record_unresolved(g, name, "root dependency not found in lockfile")
      end
    end)
  end

  # 1. exact specifier from the lockfile, 2. pinned version, 3. the only locked version of the name.
  defp resolve(g, ctx, name, ref) do
    spec = name <> "@" <> ref
    pinned = pinned(g, name, ref)

    cond do
      Map.has_key?(ctx.spec_keys, spec) -> {:ok, ctx.spec_keys[spec]}
      pinned -> {:ok, pinned}
      true -> by_name_match(ctx.by_name, name)
    end
  end

  defp by_name_match(by_name, name) do
    case Map.get(by_name, name, []) do
      [] -> :unresolved
      [k] -> {:ok, k}
      keys -> {:ambiguous, Enum.sort(keys)}
    end
  end

  defp pinned(g, name, ref) do
    k = Graph.key(name, String.replace_prefix(ref, "npm:", ""))
    if Map.has_key?(g.nodes, k), do: k, else: nil
  end

  defp by_name(g) do
    Enum.reduce(g.nodes, %{}, fn {k, n}, acc -> Map.update(acc, n.name, [k], &[k | &1]) end)
  end

  # "name@range" -> "name"; "@scope/name@range" -> "@scope/name"
  defp spec_name("@" <> rest) do
    case :binary.match(rest, "@") do
      {i, _} -> "@" <> binary_part(rest, 0, i)
      :nomatch -> "@" <> rest
    end
  end

  defp spec_name(spec) do
    case :binary.match(spec, "@") do
      {i, _} -> binary_part(spec, 0, i)
      :nomatch -> spec
    end
  end

  defp flag_ambiguous(g, parent, name, keys) do
    entry = %{
      parent: parent,
      dependency: name,
      candidates: keys,
      reason: "multiple versions locked"
    }

    %{g | ambiguous: g.ambiguous ++ [entry]}
  end

  defp record_unresolved(g, name, reason) do
    %{g | unresolved: g.unresolved ++ [%{package: name, reason: reason}]}
  end
end
