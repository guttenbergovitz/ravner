defmodule Ravner.Scans.Lockfile.Python do
  @moduledoc """
  Parsers for Python dependency files. Names are normalised with PEP 503
  (lowercase, runs of `-_.` become `-`), so `Flask`, `flask` and `FLASK` are one
  package.

    * `parse_requirements/1`: `requirements.txt`. Pinned `==` requirements only.
      Flat, so no edges; every entry is direct.
    * `parse_poetry/2`: `poetry.lock` (TOML). Edges from `[package.dependencies]`.
    * `parse_uv/1`: `uv.lock` (TOML). Edges from each package's `dependencies`.
      The project entry (`source = { virtual | editable = "." }`) gives the roots
      (`dependencies`) and development roots (`[package.dev-dependencies]`).
    * `parse_pipfile_lock/1`: `Pipfile.lock` (JSON). Flat, no edges.

  Entries that cannot be represented (unpinned, URL or path, option lines, a
  dependency with no locked package) are recorded in `unresolved`, never dropped.
  The `python` interpreter constraint is not a package; it is skipped and counted
  in `limitations`.
  """

  alias Ravner.Scans.Lockfile.Graph

  @name ~r/^([A-Za-z0-9][A-Za-z0-9._-]*)(\[[^\]]*\])?\s*==\s*([^\s,]+)$/

  # ── requirements.txt ───────────────────────────────────────────────────────

  @doc "Parses `requirements.txt` content."
  @spec parse_requirements(binary()) :: {:ok, Graph.t()}
  def parse_requirements(content) when is_binary(content) do
    g =
      content
      |> String.split("\n")
      |> Enum.map(&clean_line/1)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.reduce(Graph.new(), &requirement/2)

    g = Graph.calculate_depths(g)

    {:ok,
     %{
       g
       | limitations:
           g.limitations ++
             ["requirements.txt lists direct pins only: transitive dependencies need a lock file"]
     }}
  end

  defp clean_line(raw) do
    line =
      raw
      |> String.split(" #", parts: 2)
      |> hd()
      |> String.split(";", parts: 2)
      |> hd()
      |> String.split(" --", parts: 2)
      |> hd()
      |> String.trim()

    if line == "" or String.starts_with?(line, "#"), do: nil, else: line
  end

  defp requirement("-" <> _ = opt, g), do: unresolved(g, opt, "requirements option not supported")

  defp requirement(line, g) do
    cond do
      String.contains?(line, "@") or String.contains?(line, "/") ->
        unresolved(g, line, "not a registry requirement (URL or path)")

      match = Regex.run(@name, line) ->
        [_, name, _extras, version] = match
        {k, g} = Graph.add_node(g, normalise(name), version, :production)
        Graph.mark_root(g, k)

      true ->
        unresolved(g, line, "not pinned with ==")
    end
  end

  # ── poetry.lock ────────────────────────────────────────────────────────────

  @doc """
  Parses `poetry.lock`. `pyproject_deps` is the map of `[tool.poetry.dependencies]`
  (name => spec), or nil. Without it, unreferenced packages are roots and that is noted.
  """
  @spec parse_poetry(binary(), map() | nil) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse_poetry(content, pyproject_deps \\ nil) when is_binary(content) do
    pkgs =
      content
      |> packages_blocks()
      |> Enum.map(fn block ->
        %{
          name: field(block, "name"),
          version: field(block, "version"),
          type: if(field(block, "category") == "dev", do: :development, else: :production),
          deps: section_keys(block, "package.dependencies")
        }
      end)
      |> Enum.reject(&(&1.name == nil or &1.version == nil))

    if pkgs == [] do
      {:error, "not a poetry.lock (no [[package]] entries)"}
    else
      roots =
        case pyproject_deps do
          nil -> :infer
          deps -> {Map.keys(deps), []}
        end

      {:ok, build(pkgs, roots)}
    end
  end

  # ── uv.lock ────────────────────────────────────────────────────────────────

  @doc "Parses `uv.lock` (TOML)."
  @spec parse_uv(binary()) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse_uv(content) when is_binary(content) do
    blocks = packages_blocks(content)

    entries =
      blocks
      |> Enum.map(fn block ->
        %{
          name: field(block, "name"),
          version: field(block, "version"),
          project?: project_block?(block),
          type: if(Regex.match?(~r/^dev = true/m, block), do: :development, else: :production),
          deps: array_names(block, ~r/^dependencies = \[(.*?)^\]/ms),
          dev_deps: section_names(block, "package.dev-dependencies")
        }
      end)
      |> Enum.reject(&(&1.name == nil or &1.version == nil))

    {projects, locked} = Enum.split_with(entries, & &1.project?)

    if locked == [] do
      {:error, "not a uv.lock (no [[package]] entries)"}
    else
      roots =
        case projects do
          [] -> :infer
          [proj | _] -> {proj.deps, proj.dev_deps}
        end

      g = build(locked, roots)

      g =
        case roots do
          {prod, dev} when dev != [] -> classify_by_reachability(g, prod, dev)
          _ -> g
        end

      {:ok, g}
    end
  end

  defp project_block?(block),
    do: Regex.match?(~r/^source = \{ (virtual|editable) = "\.\/?" \}/m, block)

  # ── Pipfile.lock ───────────────────────────────────────────────────────────

  @doc "Parses `Pipfile.lock` (JSON). Flat: no edges, and no direct markers without the Pipfile."
  @spec parse_pipfile_lock(binary()) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse_pipfile_lock(content) when is_binary(content) do
    case Jason.decode(content) do
      {:ok, %{"default" => default} = lock} when is_map(default) ->
        develop = Map.get(lock, "develop") || %{}

        g =
          [{default, :production}, {develop, :development}]
          |> Enum.reduce(Graph.new(), fn {section, type}, g ->
            Enum.reduce(section, g, fn {name, spec}, g -> pipfile_entry(g, name, spec, type) end)
          end)

        g = Graph.calculate_depths(g)

        {:ok,
         %{
           g
           | limitations:
               g.limitations ++
                 [
                   "Pipfile.lock has no edges and no direct markers: direct dependencies need the Pipfile"
                 ]
         }}

      {:ok, _} ->
        {:error, "not a Pipfile.lock (no default section)"}

      {:error, _} ->
        {:error, "invalid Pipfile.lock"}
    end
  end

  defp pipfile_entry(g, name, %{"version" => "==" <> version}, type) do
    {_k, g} = Graph.add_node(g, normalise(name), version, type)
    g
  end

  defp pipfile_entry(g, name, _spec, _type),
    do: unresolved(g, name, "no pinned version in Pipfile.lock")

  # ── Shared graph building ──────────────────────────────────────────────────

  # roots: :infer, or {prod_names, dev_names} taken from a manifest or project entry.
  defp build(pkgs, roots) do
    {g, names} =
      Enum.reduce(pkgs, {Graph.new(), %{}}, fn p, {g, names} ->
        n = normalise(p.name)
        {k, g} = Graph.add_node(g, n, p.version, p.type)
        {g, Map.put(names, n, k)}
      end)

    {g, skipped} =
      Enum.reduce(pkgs, {g, 0}, fn p, acc ->
        parent = Graph.key(normalise(p.name), p.version)

        p
        |> Map.get(:deps, [])
        |> Enum.reduce(acc, fn dep, {g, skipped} ->
          cond do
            normalise(dep) == "python" ->
              {g, skipped + 1}

            Map.has_key?(names, normalise(dep)) ->
              {Graph.add_edge(g, parent, names[normalise(dep)]), skipped}

            true ->
              {unresolved(g, dep, "dependency of #{parent} not found in lock file"), skipped}
          end
        end)
      end)

    {g, root_note} =
      case roots do
        :infer ->
          {mark_unreferenced(g),
           "direct dependencies inferred from unreferenced packages (no manifest)"}

        {prod, dev} ->
          g = Enum.reduce(prod, g, &mark_named(&2, &1, :production))
          g = Enum.reduce(dev, g, &mark_named(&2, &1, :development))
          {g, nil}
      end

    notes = Enum.reject([root_note, python_note(skipped)], &is_nil/1)

    g = Graph.calculate_depths(g)
    %{g | limitations: g.limitations ++ notes}
  end

  # uv.lock has no per-package dev flag: a package is development when only
  # development roots reach it.
  defp classify_by_reachability(g, prod_names, dev_names) do
    prod_reach = reach(g, keys_for(g, prod_names))
    dev_only = MapSet.difference(reach(g, keys_for(g, dev_names)), prod_reach)

    nodes =
      Map.new(g.nodes, fn {k, n} ->
        {k, if(MapSet.member?(dev_only, k), do: %{n | type: :development}, else: n)}
      end)

    %{g | nodes: nodes}
  end

  defp keys_for(g, names) do
    wanted = MapSet.new(names, &normalise/1)
    for {k, n} <- g.nodes, MapSet.member?(wanted, n.name), do: k
  end

  defp reach(g, starts), do: MapSet.new(Map.keys(walk(g, starts, %{})))

  # Plain map as the visited set: dialyzer rejects MapSet internals inside the recursion.
  @spec walk(map(), [term()], map()) :: map()
  defp walk(_g, [], seen), do: seen

  defp walk(g, [k | rest], seen) do
    if Map.has_key?(seen, k),
      do: walk(g, rest, seen),
      else: walk(g, g.nodes[k].children ++ rest, Map.put(seen, k, true))
  end

  defp python_note(0), do: nil
  defp python_note(n), do: "#{n} python interpreter constraint(s) skipped: not packages"

  defp mark_unreferenced(g) do
    g.nodes
    |> Enum.filter(fn {_k, n} -> n.parents == [] end)
    |> Enum.reduce(g, fn {k, _}, g -> Graph.mark_root(g, k) end)
  end

  defp mark_named(g, name, type) do
    n = normalise(name)

    case Enum.find(Map.keys(g.nodes), fn k -> g.nodes[k].name == n end) do
      nil -> unresolved(g, name, "root dependency not found in lock file")
      k -> Graph.mark_root(g, k, type)
    end
  end

  # ── TOML helpers (the subset these lock files use) ─────────────────────────

  defp packages_blocks(content) do
    [_header | blocks] = String.split(content, "[[package]]")
    blocks
  end

  defp field(block, key) do
    case Regex.run(~r/^#{key} = "([^"]*)"/m, block) do
      [_, value] -> value
      _ -> nil
    end
  end

  # Keys of a `[section]` table: `key = value` lines until the next table header.
  defp section_keys(block, section) do
    block
    |> section_body(section)
    |> String.split("\n", trim: true)
    |> Enum.flat_map(fn line ->
      case Regex.run(~r/^"?([A-Za-z0-9][A-Za-z0-9._-]*)"?\s*=/, String.trim(line)) do
        [_, key] -> [key]
        _ -> []
      end
    end)
  end

  defp section_names(block, section) do
    block
    |> section_body(section)
    |> then(&Regex.scan(~r/name = "([^"]+)"/, &1, capture: :all_but_first))
    |> List.flatten()
  end

  defp section_body(block, section) do
    case Regex.run(~r/^\[#{Regex.escape(section)}\]\n(.*?)(?=^\[|\z)/ms, block,
           capture: :all_but_first
         ) do
      [body] -> body
      _ -> ""
    end
  end

  defp array_names(block, regex) do
    case Regex.run(regex, block, capture: :all_but_first) do
      [inner] ->
        Regex.scan(~r/name = "([^"]+)"/, inner, capture: :all_but_first) |> List.flatten()

      _ ->
        []
    end
  end

  # PEP 503 normalisation.
  defp normalise(name), do: name |> String.downcase() |> String.replace(~r/[-_.]+/, "-")

  defp unresolved(g, name, reason) do
    %{g | unresolved: g.unresolved ++ [%{package: name, reason: reason}]}
  end
end
