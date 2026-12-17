defmodule Ravner.Scans.Lockfile.Npm do
  @moduledoc """
  Parser for npm `package-lock.json` (lockfile v2/v3, `packages` map).

  Port of `internal/lockfile/parse.go` (`ParseNPMLockGraph`) from angry-turnip.
  Differences from the Go original, all deliberate:

    * child resolution walks the `node_modules` hierarchy and is deterministic;
      when a name matches several versions the edge is recorded in `ambiguous`
      instead of being picked from map iteration order;
    * dependencies that match no locked package are recorded in `unresolved`.

  Edges come from `dependencies` and `optionalDependencies`; peer dependencies
  are not edges. The `optionalDependencies` difference from angry-turnip is
  deliberate (optional packages are installed on matching platforms) and
  the peer gap is recorded in `limitations`.

  Lockfile v1 (nested `dependencies` tree) is not supported and returns an error.
  """

  alias Ravner.Scans.Lockfile.Graph

  @limitation "peerDependencies are not graph edges"

  @doc "Parses the content of a `package-lock.json` into a `Graph`."
  @spec parse(binary()) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(content) when is_binary(content) do
    case Jason.decode(content) do
      {:ok, %{"packages" => packages}} when is_map(packages) ->
        {:ok, build(packages)}

      {:ok, _} ->
        {:error, "npm lockfile has no \"packages\" map (lockfile v1 is not supported)"}

      {:error, _} ->
        {:error, "invalid package-lock.json"}
    end
  end

  defp build(packages) do
    {g, path_keys} = add_packages(packages)
    g = add_edges(g, packages, path_keys)
    g = add_roots(g, packages, path_keys)
    g = %{g | limitations: [@limitation]}
    Graph.calculate_depths(g)
  end

  # Nodes: every locked package except the project root (path "").
  defp add_packages(packages) do
    Enum.reduce(packages, {Graph.new(), %{}}, fn
      {"", _}, acc ->
        acc

      {path, %{"version" => version} = pkg}, {g, pk} when is_binary(version) and version != "" ->
        case package_name(path) do
          "" ->
            {g, pk}

          name ->
            type = if pkg["dev"] == true, do: :development, else: :production
            {k, g} = Graph.add_node(g, name, version, type)
            {g, Map.put(pk, path, k)}
        end

      _, acc ->
        acc
    end)
  end

  # Name is whatever follows the last `node_modules/` segment (scoped names included).
  defp package_name(path) do
    path |> String.split("node_modules/") |> List.last() |> to_string()
  end

  defp add_edges(g, packages, path_keys) do
    Enum.reduce(packages, g, fn {path, pkg}, g ->
      case Map.fetch(path_keys, path) do
        {:ok, parent_key} ->
          pkg
          |> declared_names()
          |> Enum.reduce(g, fn child_name, g ->
            link(g, path, parent_key, child_name, path_keys)
          end)

        :error ->
          g
      end
    end)
  end

  defp add_roots(g, packages, path_keys) do
    root = Map.get(packages, "", %{})

    g =
      root
      |> declared_names()
      |> Enum.reduce(g, fn name, g -> mark_root(g, name, path_keys, nil) end)

    g =
      root
      |> Map.get("devDependencies", %{})
      |> Map.keys()
      |> Enum.reduce(g, fn name, g -> mark_root(g, name, path_keys, :development) end)

    # Fallback (as in angry-turnip): no declared roots, so treat unreferenced packages as roots.
    if g.roots == [] do
      g
      |> Graph.unreferenced_keys()
      |> Enum.reduce(g, fn k, g -> Graph.mark_root(g, k) end)
    else
      g
    end
  end

  defp declared_names(pkg) do
    (Map.get(pkg, "dependencies", %{}) |> Map.keys()) ++
      (Map.get(pkg, "optionalDependencies", %{}) |> Map.keys())
  end

  defp mark_root(g, name, path_keys, type) do
    case resolve(path_keys, "", name) do
      {:ok, k} ->
        Graph.mark_root(g, k, type)

      {:ambiguous, [k | _] = keys} ->
        g |> record_ambiguous("", name, keys) |> Graph.mark_root(k, type)

      :unresolved ->
        record_unresolved(g, name, "root dependency not found in lockfile")
    end
  end

  defp link(g, parent_path, parent_key, child_name, path_keys) do
    case resolve(path_keys, parent_path, child_name) do
      {:ok, child_key} ->
        Graph.add_edge(g, parent_key, child_key)

      {:ambiguous, [child_key | _] = keys} ->
        g
        |> record_ambiguous(parent_key, child_name, keys)
        |> Graph.add_edge(parent_key, child_key)

      :unresolved ->
        record_unresolved(g, child_name, "dependency of #{parent_key} not found in lockfile")
    end
  end

  # 1. Walk the node_modules hierarchy from the parent outward.
  # 2. Fall back to any locked package with the same name.
  defp resolve(path_keys, parent_path, child_name) do
    case find_in_hierarchy(path_keys, parent_path, child_name) do
      {:ok, k} ->
        {:ok, k}

      :error ->
        case path_keys
             |> Map.values()
             |> Enum.uniq()
             |> Enum.filter(&same_name?(&1, child_name)) do
          [] -> :unresolved
          [k] -> {:ok, k}
          keys -> {:ambiguous, Enum.sort(keys)}
        end
    end
  end

  defp find_in_hierarchy(path_keys, curr, child_name) do
    candidate =
      if curr == "",
        do: "node_modules/" <> child_name,
        else: curr <> "/node_modules/" <> child_name

    case Map.fetch(path_keys, candidate) do
      {:ok, k} -> {:ok, k}
      :error when curr == "" -> :error
      :error -> find_in_hierarchy(path_keys, parent_path(curr), child_name)
    end
  end

  defp parent_path(curr) do
    case String.split(curr, "/node_modules/") do
      [_single] -> ""
      parts -> parts |> Enum.drop(-1) |> Enum.join("/node_modules/")
    end
  end

  defp same_name?(key, name) do
    String.starts_with?(key, name <> "@")
  end

  defp record_ambiguous(g, parent, name, keys) do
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
