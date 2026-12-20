defmodule Ravner.Scans.Lockfile.Pnpm do
  @moduledoc """
  Parser for pnpm `pnpm-lock.yaml`.

  Supports two layouts:

    * pnpm v9+: resolution data in `packages`, dependency edges in `snapshots`.
    * pnpm v6-v8: dependency edges inside each `packages` entry.

  Unlike angry-turnip (`ParsePnpmLockGraph`), which reads only `packages` and
  therefore produces no edges for pnpm v9 lockfiles, this parser reads
  `snapshots` when present. A dependency that cannot be matched to a locked
  package is recorded in `unresolved`, never dropped silently.

  Dev/prod classification: uses the `dev` flag when the lockfile has it (v6-v8).
  For v9, a package is `development` when it is reachable only from
  `devDependencies` of the importer.

  `dependencies` and `optionalDependencies` both become edges (optional ones
  are installed on matching platforms, e.g. fsevents). Peer dependencies are
  not edges (noted in `limitations`).
  """

  alias Ravner.Scans.Lockfile.Graph

  @limitation "peerDependencies are not graph edges"

  @doc "Parses the content of a `pnpm-lock.yaml` into a `Graph`."
  @spec parse(binary()) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(content) when is_binary(content) do
    case YamlElixir.read_from_string(content) do
      {:ok, %{"lockfileVersion" => _} = doc} -> {:ok, build(doc)}
      {:ok, _} -> {:error, "not a pnpm lockfile (no lockfileVersion)"}
      _ -> {:error, "invalid pnpm-lock.yaml"}
    end
  end

  defp build(doc) do
    packages = Map.get(doc, "packages") || %{}
    snapshots = Map.get(doc, "snapshots")
    importer = root_importer(doc)

    {g, key_by_raw} = add_packages(packages)
    g = add_edges(g, packages, snapshots, key_by_raw)
    g = add_roots(g, importer)
    g = assign_dev_types(g, importer)
    g = %{g | limitations: [@limitation]}
    Graph.calculate_depths(g)
  end

  # pnpm v6+ keeps roots under importers["."]; v5 keeps them at top level.
  defp root_importer(doc) do
    case get_in(doc, ["importers", "."]) do
      %{} = imp -> imp
      _ -> doc
    end
  end

  defp add_packages(packages) do
    Enum.reduce(packages, {Graph.new(), %{}}, fn {raw, meta}, {g, kb} ->
      case split_key(raw) do
        {name, version} ->
          type = if is_map(meta) and meta["dev"] == true, do: :development, else: :production
          {k, g} = Graph.add_node(g, name, version, type)
          {g, Map.put(kb, raw, k)}

        nil ->
          {g, kb}
      end
    end)
  end

  defp add_edges(g, packages, snapshots, key_by_raw) do
    edges_source =
      if is_map(snapshots) do
        snapshots
      else
        Map.new(packages, fn {raw, meta} -> {raw, meta} end)
      end

    Enum.reduce(edges_source, g, fn {raw, meta}, g ->
      with {name, version} <- split_key(raw),
           parent when is_binary(parent) <- Map.get(key_by_raw, raw) || lookup(g, name, version) do
        meta
        |> deps_of()
        |> Enum.reduce(g, fn {child_name, child_ref}, g ->
          link(g, parent, child_name, child_ref)
        end)
      else
        _ -> g
      end
    end)
  end

  defp lookup(g, name, version) do
    k = Graph.key(name, version)
    if Map.has_key?(g.nodes, k), do: k, else: nil
  end

  defp deps_of(meta) when is_map(meta) do
    to_pairs(Map.get(meta, "dependencies")) ++ to_pairs(Map.get(meta, "optionalDependencies"))
  end

  defp deps_of(_), do: []

  defp to_pairs(%{} = m), do: Enum.map(m, fn {k, v} -> {k, ref_version(v)} end)
  defp to_pairs(_), do: []

  defp link(g, parent, child_name, child_ref) do
    case clean_version(child_ref) do
      nil ->
        record_unresolved(g, child_name, "dependency of #{parent} has no version")

      version ->
        case lookup(g, child_name, version) do
          nil -> record_unresolved(g, child_name, "dependency of #{parent} not found in lockfile")
          child_key -> Graph.add_edge(g, parent, child_key)
        end
    end
  end

  defp add_roots(g, importer) do
    deps =
      importer
      |> root_pairs("dependencies")
      |> Kernel.++(root_pairs(importer, "optionalDependencies"))

    dev = root_pairs(importer, "devDependencies")

    Enum.reduce(deps ++ dev, g, fn {name, ref}, g ->
      case clean_version(ref) do
        nil ->
          g

        version ->
          case lookup(g, name, version) do
            nil -> record_unresolved(g, name, "root dependency not found in lockfile")
            k -> Graph.mark_root(g, k)
          end
      end
    end)
  end

  # v9 has no `dev` flag: a package reachable from production roots is production;
  # one reachable only from dev roots is development.
  defp assign_dev_types(g, importer) do
    if Enum.any?(g.nodes, fn {_k, n} -> n.type == :development end) do
      g
    else
      prod_roots = keys_for(g, importer, "dependencies")
      dev_roots = keys_for(g, importer, "devDependencies")
      prod_reach = reachable(g, prod_roots)

      reachable(g, dev_roots)
      |> Enum.reject(&MapSet.member?(prod_reach, &1))
      |> Enum.reduce(g, fn k, g ->
        update_in(g.nodes[k], fn n -> %{n | type: :development} end)
      end)
    end
  end

  defp root_pairs(importer, field), do: importer |> Map.get(field) |> to_pairs()

  defp keys_for(g, importer, field) do
    importer
    |> root_pairs(field)
    |> Enum.flat_map(fn {name, ref} ->
      case clean_version(ref) && lookup(g, name, clean_version(ref)) do
        k when is_binary(k) -> [k]
        _ -> []
      end
    end)
  end

  defp reachable(g, roots), do: MapSet.new(Map.keys(walk(g, roots, %{})))

  # Plain map as the visited set: dialyzer rejects MapSet internals inside the recursion.
  @spec walk(map(), [term()], map()) :: map()
  defp walk(_g, [], seen), do: seen

  defp walk(g, [k | rest], seen) do
    if Map.has_key?(seen, k) do
      walk(g, rest, seen)
    else
      children = g.nodes[k].children
      walk(g, children ++ rest, Map.put(seen, k, true))
    end
  end

  # "name@version" or "/name@version" or "@scope/name@version", with optional
  # peer suffixes "(peer@x)" or "_peer@x". Returns {name, version} or nil.
  defp split_key(raw) when is_binary(raw) do
    base = raw |> strip_peer_parens() |> String.trim_leading("/")

    at =
      case base do
        "@" <> rest ->
          case :binary.match(rest, "@") do
            {i, _} -> i + 1
            :nomatch -> nil
          end

        _ ->
          case :binary.match(base, "@") do
            {i, _} -> i
            :nomatch -> nil
          end
      end

    case at do
      nil ->
        nil

      i ->
        name = binary_part(base, 0, i)
        version = base |> binary_part(i + 1, byte_size(base) - i - 1) |> clean_version()

        if name == "" or is_nil(version), do: nil, else: {name, version}
    end
  end

  defp split_key(_), do: nil

  defp strip_peer_parens(s) do
    case :binary.match(s, "(") do
      {i, _} when i > 0 -> binary_part(s, 0, i)
      _ -> s
    end
  end

  # Dependency reference values: plain version, "1.2.0(peer@x)", "1.2.0_peer@x",
  # or a map {specifier, version} (pnpm v6+ importers). Links are not registry packages.
  defp ref_version(%{"version" => v}) when is_binary(v), do: v
  defp ref_version(v) when is_binary(v), do: v
  defp ref_version(_), do: nil

  defp clean_version(nil), do: nil
  defp clean_version("link:" <> _), do: nil

  defp clean_version(v) when is_binary(v) do
    v
    |> strip_peer_parens()
    |> String.split("_", parts: 2)
    |> hd()
    |> String.split("/", parts: 2)
    |> hd()
    |> case do
      "" -> nil
      cleaned -> cleaned
    end
  end

  defp clean_version(_), do: nil

  defp record_unresolved(g, name, reason) do
    %{g | unresolved: g.unresolved ++ [%{package: name, reason: reason}]}
  end
end
