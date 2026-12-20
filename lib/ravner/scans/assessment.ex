defmodule Ravner.Scans.Assessment do
  @moduledoc """
  One SCA assessment from lockfile contents: parse → graph → vulnerability lookup →
  policy decision with evidence → report rows.

  Pure orchestration. It does no database work and no fetching of files; the caller
  supplies `[{filename, content}]` and the lookup options (`Ravner.Vulns.Lookup`
  options, so tests can inject HTTP). Persistence and the repository pipeline are
  wired on top of this.

  Result:

    * `:evaluation` — `Ravner.Policy.evaluate/3` result (overall, decisions,
      evidence_state, scan_incomplete, counts).
    * `:rows` — `Ravner.Export.rows/2` output, ready for JSON, CSV, Markdown or SARIF.
    * `:scan` — the coverage counts that were fed to the evidence assessment.
    * `:graphs` — per lockfile: `%{file, ecosystem, packages, status}` where status is
      `:ok` or `{:error, reason}`.
    * `:notes` — everything that degraded the result (parse errors, lookup gaps).
  """

  alias Ravner.Policy
  alias Ravner.Scans.Lockfile.{Cargo, Composer, GoMod, Hex, Maven, Npm, Pnpm, Python, Yarn}
  alias Ravner.Vulns.Lookup
  alias Ravner.Export

  # Lockfile filename → {ecosystem key (matches Vulns.Osv), parser function}.
  # Ecosystem keys are the lowercase names Osv maps to OSV names.
  @parsers %{
    "package-lock.json" => {"npm", &Npm.parse/1},
    "pnpm-lock.yaml" => {"npm", &Pnpm.parse/1},
    "yarn.lock" => {"npm", &Yarn.parse/1},
    "uv.lock" => {"pypi", &Python.parse_uv/1},
    "go.mod" => {"go", &GoMod.parse/1},
    "pom.xml" => {"maven", &Maven.parse/1},
    "composer.lock" => {"composer", &Composer.parse/1},
    "Cargo.lock" => {"cargo", &Cargo.parse/1},
    "mix.lock" => {"hex", &Hex.parse/1},
    "requirements.txt" => {"pypi", &Python.parse_requirements/1},
    "poetry.lock" => {"pypi", &Python.parse_poetry/1},
    "Pipfile.lock" => {"pypi", &Python.parse_pipfile_lock/1}
  }

  @doc "Lockfile names this assessment understands."
  def supported_lockfiles, do: Map.keys(@parsers)

  # Production policy used by surface-repository scans. It is built in, not loaded
  # from the scanned repository: an exception in a repo-supplied policy would let the
  # repo hide its own findings.
  @default_policy """
  version: 1
  rules:
    - name: known-exploited
      decision: BLOCK
      known_exploited: true
    - name: critical-production
      decision: BLOCK
      min_severity: critical
      production_only: true
    - name: high-production
      decision: REVIEW
      min_severity: high
      production_only: true
    - name: medium-production
      decision: REVIEW
      min_severity: medium
      production_only: true
  """

  @doc "The built-in policy applied to repository scans."
  @spec default_policy() :: Policy.t()
  def default_policy do
    {:ok, policy} = Policy.parse(@default_policy)
    policy
  end

  @doc """
  Runs the assessment. Result keys: `:evaluation`, `:rows`, `:scan`, `:graphs`,
  `:dependencies` (one map per resolved package), `:notes`.

  Options:
    * `:policy` — `Ravner.Policy` struct (required).
    * `:now` — passed to `Policy.evaluate/3` (default today).
    * `:lookup` — keyword options for `Ravner.Vulns.Lookup.run/2`.
    * `:lookup_fun` — `fn queries, opts -> {:ok, map, notes} | {:partial, map, notes, failed} | {:error, reason} end`;
      defaults to `Ravner.Vulns.Lookup.run/2`. Tests use it to avoid the network.
  """
  @spec run([{String.t(), binary()}], keyword()) :: map()
  def run(lockfiles, opts) when is_list(lockfiles) do
    policy = Keyword.fetch!(opts, :policy)
    lookup_fun = Keyword.get(opts, :lookup_fun, &Lookup.run/2)

    parsed = Enum.map(lockfiles, &parse_one/1)

    graphs = Enum.map(parsed, fn {meta, _} -> meta end)
    parse_failures = Enum.filter(graphs, &match?(%{status: {:error, _}}, &1))
    ok = for {%{status: :ok} = meta, graph} <- parsed, do: {meta, graph}

    queries =
      ok |> Enum.flat_map(fn {meta, g} -> queries_for(meta.ecosystem, g) end) |> Enum.uniq()

    production = production_set(ok)

    total = length(queries)

    {findings, scan, lookup_notes} =
      case queries do
        [] ->
          {[], scan_counts(0, 0, length(parse_failures)), []}

        _ ->
          case lookup_fun.(queries, Keyword.get(opts, :lookup, [])) do
            {:ok, by_query, notes} ->
              findings = by_query |> Map.values() |> List.flatten()
              {findings, scan_counts(total, 0, length(parse_failures)), notes}

            # Some queries were not checked against a source. Counted as failed, so the
            # scan is partial and earlier findings for them are kept, not deleted.
            {:partial, by_query, notes, failed} ->
              findings = by_query |> Map.values() |> List.flatten()
              {findings, scan_counts(total, failed, length(parse_failures)), notes}

            {:error, reason} ->
              {[], scan_counts(total, total, length(parse_failures)),
               ["vulnerability lookup failed: #{inspect(reason)}"]}
          end
      end

    resolution = resolution(ok)

    evaluation =
      Policy.evaluate(findings, policy,
        now: Keyword.get(opts, :now, Date.utc_today()),
        production: production,
        scan: scan,
        resolution: resolution
      )

    %{
      evaluation: evaluation,
      rows: Export.rows(findings, evaluation),
      scan: scan,
      graphs: graphs,
      dependencies: dependencies(ok),
      notes: parse_notes(parse_failures) ++ lookup_notes ++ resolution_notes(resolution, ok)
    }
  end

  # One entry per resolved package per lockfile, for persisting the dependency graph.
  defp dependencies(ok) do
    for {meta, graph} <- ok, node <- Map.values(graph.nodes) do
      %{
        file: meta.file,
        ecosystem: meta.ecosystem,
        name: node.name,
        version: node.version,
        type: Atom.to_string(node.type),
        direct: node.direct,
        depth: node.depth,
        depends_on: node.children |> Enum.sort(),
        parents: node.parents |> Enum.sort()
      }
    end
  end

  # ─── Parsing ──────────────────────────────────────────────────────────────────

  defp parse_one({filename, content}) do
    base = Path.basename(filename)

    case Map.fetch(@parsers, base) do
      {:ok, {eco, parser}} ->
        case safe_parse(parser, content) do
          {:ok, graph} ->
            {%{file: filename, ecosystem: eco, packages: map_size(graph.nodes), status: :ok},
             graph}

          {:error, reason} ->
            {%{file: filename, ecosystem: eco, packages: 0, status: {:error, reason}}, nil}
        end

      :error ->
        {%{file: filename, ecosystem: nil, packages: 0, status: {:error, "unsupported lockfile"}},
         nil}
    end
  end

  defp safe_parse(parser, content) do
    case parser.(content) do
      {:ok, graph} -> {:ok, graph}
      {:error, reason} -> {:error, reason}
      other -> {:error, "unexpected parser result: #{inspect(other)}"}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  # ─── Queries, production set, resolution ──────────────────────────────────────

  defp queries_for(eco, graph) do
    graph.nodes |> Map.values() |> Enum.map(&{eco, &1.name, &1.version})
  end

  defp production_set(ok) do
    for {meta, graph} <- ok,
        node <- Map.values(graph.nodes),
        node.type == :production,
        into: MapSet.new() do
      {meta.ecosystem, node.name, node.version}
    end
  end

  defp resolution(ok) do
    defects? =
      Enum.any?(ok, fn {_meta, g} ->
        g.ambiguous != [] or g.unresolved != [] or g.limitations != []
      end)

    %{defects: defects?}
  end

  defp resolution_notes(%{defects: false}, _ok), do: []

  defp resolution_notes(%{defects: true}, ok) do
    for {meta, g} <- ok,
        g.ambiguous != [] or g.unresolved != [] or g.limitations != [] do
      "#{meta.file}: dependency graph incomplete " <>
        "(#{length(g.ambiguous)} ambiguous, #{length(g.unresolved)} unresolved, " <>
        "#{length(g.limitations)} limitation(s))"
    end
  end

  defp parse_notes(failures) do
    Enum.map(failures, fn %{file: f, status: {:error, reason}} ->
      "#{f}: not parsed (#{reason}); its packages are not assessed"
    end)
  end

  # ─── Coverage counts ──────────────────────────────────────────────────────────

  # A lockfile that does not parse is unknown dependency coverage. It is counted as
  # unsupported so the evidence rules treat the scan as incomplete.
  defp scan_counts(total, failed, unparsed) do
    scanned = total - failed

    %{
      total: total + unparsed,
      scanned: scanned,
      failed: failed,
      skipped: 0,
      unsupported: unparsed
    }
  end
end
