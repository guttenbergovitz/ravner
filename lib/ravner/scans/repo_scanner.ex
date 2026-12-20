defmodule Ravner.Scans.RepoScanner do
  @moduledoc """
  Repository Software Composition Analysis (SCA) scanner engine.

  Fetches lockfiles and package manifests from connected VCS repositories
  (Bitbucket, GitHub, GitLab), parses dependency graphs via `ManifestParser`,
  and correlates them with Google OSV.dev via `CveCache`.

  Results are persisted in `project_repository_vulnerabilities`, roll-up counters
  are updated on `project_repositories`, and the attached domains' risk is recalculated.
  No shadow `SecurityScan` rows are written; the findings reach a domain's report through
  `SecurityScans.unified_findings_for_domain/1` (ADR 0026).
  """

  require Logger

  import Ecto.Query

  alias Ravner.Integrations.VCS
  alias Ravner.Inventory.ProjectRepository
  alias Ravner.Repo
  alias Ravner.Scans.Assessment
  alias Ravner.Scans.LicenseRegistry
  alias Ravner.Scans.SupplyChecks

  alias Ravner.Vulns.Osv
  alias Ravner.Scans.ManifestParser
  alias Ravner.Scans.ProjectRepositoryDependency
  alias Ravner.Scans.ProjectRepositoryScan
  alias Ravner.Scans.ProjectRepositoryVulnerability

  @doc """
  Runs dependency vulnerability scan for a given repository.
  """
  @spec scan_repository(ProjectRepository.t() | integer(), keyword()) ::
          {:ok, map()} | {:error, String.t()}
  def scan_repository(repo_or_id, opts \\ [])

  def scan_repository(repo_id, opts) when is_integer(repo_id) do
    case Repo.get(ProjectRepository, repo_id) do
      nil -> {:error, "Repository #{repo_id} not found"}
      repo -> scan_repository(repo, opts)
    end
  end

  def scan_repository(%ProjectRepository{} = repo, opts) do
    result = run_repository_scan(repo, opts)

    # Open security views (domain card, report) must follow a repo scan that did not start
    # from them: admin, VCS panel, bulk, cron.
    repo
    |> Ravner.Inventory.affected_domain_ids()
    |> Enum.each(&Ravner.SecurityScans.broadcast_scan_changed/1)

    result
  end

  defp run_repository_scan(%ProjectRepository{} = repo, opts) do
    provider = repo.provider || VCS.detect_provider_from_url(repo.url)
    repo_slug = repo.external_id || VCS.extract_slug_from_url(repo.url)
    branch = repo.default_branch || "main"

    if is_nil(repo_slug) do
      mark_scan_error(repo, "Unable to determine repository slug from URL '#{repo.url}'")
      {:error, "Unable to determine repository slug from URL"}
    else
      creds = VCS.resolve_credentials(provider)

      if is_nil(creds) do
        mark_scan_error(
          repo,
          "No active integration credentials configured for #{provider}"
        )

        {:error, "No active integration credentials configured for #{provider}"}
      else
        do_scan(repo, provider, repo_slug, branch, creds, opts)
      end
    end
  end

  @doc """
  Scans all repositories resolved for a domain via `Ravner.Inventory.resolve_repositories_for_domain/1`
  (Application-linked M:N repos, direct domain repos, and project fallback repos).
  """
  @spec scan_domain_repositories(integer(), keyword()) :: {:ok, [map()]}
  def scan_domain_repositories(domain_id, opts \\ []) do
    repos =
      case Repo.get(Ravner.Domains.Domain, domain_id) do
        nil -> []
        domain -> Ravner.Inventory.resolve_repositories_for_domain(domain)
      end

    results =
      Enum.map(repos, fn repo ->
        case scan_repository(repo, opts) do
          {:ok, res} -> res
          {:error, reason} -> %{repository: repo, error: reason}
        end
      end)

    {:ok, results}
  end

  @doc """
  Fetches and parses manifest dependencies for a given repository.
  Returns `{:ok, [{package_name, version, ecosystem, manifest_file}]}` or `{:error, reason}`.
  """
  @spec fetch_manifest_dependencies(ProjectRepository.t() | integer()) ::
          {:ok, [{String.t(), String.t(), String.t(), String.t()}]} | {:error, String.t()}
  def fetch_manifest_dependencies(repo_or_id)

  def fetch_manifest_dependencies(repo_id) when is_integer(repo_id) do
    case Repo.get(ProjectRepository, repo_id) do
      nil -> {:error, "Repository #{repo_id} not found"}
      repo -> fetch_manifest_dependencies(repo)
    end
  end

  def fetch_manifest_dependencies(%ProjectRepository{} = repo) do
    provider = repo.provider || VCS.detect_provider_from_url(repo.url)
    repo_slug = repo.external_id || VCS.extract_slug_from_url(repo.url)
    branch = repo.default_branch || "main"

    if is_nil(repo_slug) do
      {:error, "Unable to determine repository slug from URL"}
    else
      case VCS.resolve_credentials(provider) do
        nil ->
          {:error, "No active integration credentials configured for #{provider}"}

        creds ->
          {:ok, fetch_extracted_dependencies(provider, repo_slug, branch, creds)}
      end
    end
  end

  # ─── Internal Scan Pipeline ──────────────────────────────────────────────────

  defp fetch_extracted_dependencies(provider, repo_slug, branch, creds) do
    manifest_files = ManifestParser.known_manifest_files()

    Enum.reduce_while(manifest_files, {:ok, []}, fn filename, {:ok, acc} ->
      case VCS.fetch_file(provider, repo_slug, filename, branch, creds) do
        {:ok, content} when is_binary(content) ->
          parsed =
            Enum.map(ManifestParser.parse(filename, content), fn {pkg, ver, eco} ->
              {pkg, ver, eco, filename}
            end)

          {:cont, {:ok, acc ++ parsed}}

        {:error, reason} ->
          if VCS.file_absent_error?({:error, reason}) do
            {:cont, {:ok, acc}}
          else
            {:halt, {:error, reason}}
          end
      end
    end)
    |> case do
      {:ok, dependencies} ->
        {:ok, Enum.uniq_by(dependencies, fn {pkg, ver, eco, _file} -> {pkg, ver, eco} end)}

      error ->
        error
    end
  end

  # Repository scan: lockfiles → Assessment (graph, lookup, policy, evidence) → persisted
  # scan, dependency graph and vulnerability rows. Replaces the former manifest and
  # OSV-only path. A repository with no assessable lockfile is `unverified`, not clean.
  defp do_scan(repo, provider, repo_slug, branch, creds, opts) do
    scan_started_at = System.monotonic_time(:millisecond)
    set_scan_status(repo.id, "scanning")
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    case fetch_lockfiles(provider, repo_slug, branch, creds) do
      {:error, reason} ->
        mark_scan_error(repo, reason)
        {:error, reason}

      {:ok, files} ->
        result =
          Assessment.run(files,
            policy: Assessment.default_policy(),
            now: now,
            lookup: Application.get_env(:ravner, :repo_scan_lookup, [])
          )

        {iac_files, iac_gaps} = fetch_iac_files(provider, repo_slug, branch, creds)

        lockfiles =
          Enum.filter(files, fn {name, _} -> name in Assessment.supported_lockfiles() end)

        supply_checks =
          SupplyChecks.build(lockfiles, iac_files, iac_gaps, registry: registry_fun())

        vulnerability_attrs = persist_assessment(repo, files, result, now, supply_checks)
        updated_repo = Repo.get!(ProjectRepository, repo.id)

        recalculate_affected_domain_risks(updated_repo)

        critical = Enum.count(vulnerability_attrs, &(&1.severity == "critical"))

        if critical > 0 do
          Ravner.Notifications.dispatch_critical_vulnerabilities(
            updated_repo,
            vulnerability_attrs
          )
        end

        Ravner.Notifications.dispatch_policy_alerts(updated_repo, vulnerability_attrs)

        # Accepted risk is labelled, not removed: it still counts as exposure in the stats below.
        open = vulnerability_attrs

        duration_ms = System.monotonic_time(:millisecond) - scan_started_at

        Ravner.Telemetry.Synthetic.emit_sca_scan(
          %{
            duration_ms: duration_ms,
            vulnerability_count: length(vulnerability_attrs),
            critical_count: critical,
            high_count: Enum.count(vulnerability_attrs, &(&1.severity == "high")),
            known_exploited_count: Enum.count(open, & &1.known_exploited),
            blocked_count: Enum.count(open, &(&1.policy_decision == "BLOCK")),
            review_count: Enum.count(open, &(&1.policy_decision == "REVIEW"))
          },
          %{
            "vcs.provider" => to_string(provider),
            "vcs.repository.name" => repo_slug,
            "vcs.repository.url" => repo.url,
            "ravner.project_id" => repo.project_id,
            "ravner.domain_id" => repo.domain_id
          }
        )

        # Scan repository configuration files for secrets & credentials
        Ravner.Scans.SecretsScanner.scan_repository_files(
          repo,
          provider,
          repo_slug,
          branch,
          creds,
          opts
        )

        {:ok, %{repository: updated_repo, vulnerabilities: vulnerability_attrs}}
    end
  rescue
    e ->
      Logger.error("Repository scan failed for #{repo.url}: #{inspect(e)}")
      mark_scan_error(repo, Exception.message(e))
      {:error, Exception.message(e)}
  end

  # Every lockfile Assessment understands, plus the known manifests it cannot assess
  # (for example Gemfile.lock). package.json is only reported when no JavaScript lockfile
  # exists, since the lockfile is what pins the versions.
  # Outbound npm licence lookups only when switched on (see LicenseRegistry).
  defp registry_fun do
    if LicenseRegistry.enabled?(), do: &LicenseRegistry.fill/2, else: nil
  end

  # IaC inputs: the root Dockerfile, the root Bitbucket Pipelines config, and every
  # GitHub Actions workflow under .github/workflows. Missing files are not gaps; a
  # failed fetch or listing is, so the IaC check stays partial.
  defp fetch_iac_files(provider, repo_slug, branch, creds) do
    {workflows, list_gaps} =
      case VCS.list_directory(provider, repo_slug, ".github/workflows", branch, creds) do
        {:ok, paths} ->
          {Enum.filter(paths, &String.ends_with?(&1, [".yml", ".yaml"])), []}

        {:error, reason} ->
          {[], [".github/workflows: could not be listed (#{reason})"]}
      end

    candidates = ["Dockerfile", "bitbucket-pipelines.yml"] ++ workflows

    {files, fetch_gaps} =
      Enum.reduce(candidates, {[], []}, fn path, {files, gaps} ->
        case VCS.fetch_file(provider, repo_slug, path, branch, creds) do
          {:ok, content} when is_binary(content) ->
            {[{path, content} | files], gaps}

          {:error, reason} ->
            if VCS.file_absent_error?({:error, reason}) do
              {files, gaps}
            else
              {files, gaps ++ ["#{path}: could not be fetched (#{reason})"]}
            end
        end
      end)

    {Enum.reverse(files), list_gaps ++ fetch_gaps}
  end

  defp fetch_lockfiles(provider, repo_slug, branch, creds) do
    candidates =
      Enum.uniq(Assessment.supported_lockfiles() ++ ManifestParser.known_manifest_files())

    Enum.reduce_while(candidates, {:ok, []}, fn filename, {:ok, acc} ->
      case VCS.fetch_file(provider, repo_slug, filename, branch, creds) do
        {:ok, content} when is_binary(content) ->
          {:cont, {:ok, [{filename, content} | acc]}}

        {:error, reason} ->
          if VCS.file_absent_error?({:error, reason}) do
            {:cont, {:ok, acc}}
          else
            {:halt, {:error, reason}}
          end
      end
    end)
    |> case do
      {:ok, files} -> {:ok, drop_manifests_covered_by_lockfiles(Enum.reverse(files))}
      error -> error
    end
  end

  @js_lockfiles ["package-lock.json", "yarn.lock", "pnpm-lock.yaml"]

  defp drop_manifests_covered_by_lockfiles(files) do
    names = Enum.map(files, fn {name, _} -> name end)

    if Enum.any?(@js_lockfiles, &(&1 in names)) do
      Enum.reject(files, fn {name, _} -> name == "package.json" end)
    else
      files
    end
  end

  # Writes the scan, its dependency graph and its vulnerability rows, replacing the
  # previous ones, and updates the repository counters. Returns the vulnerability attrs.
  # A complete scan replaces the repository's vulnerability rows. An incomplete one (unparsed
  # lockfile, failed lookup, partial evidence) must not erase them: rows it re-derives are
  # refreshed, the rest are kept, so absence of evidence never reads as "no vulnerabilities".
  defp persist_assessment(repo, files, result, now, supply_checks) do
    evaluation = result.evaluation
    evidence = evaluation.evidence_state
    complete? = evidence == :complete
    findings = result.rows

    dependency_index =
      Map.new(result.dependencies, &{{&1.ecosystem, &1.name, &1.version}, &1})

    vulnerability_attrs =
      Enum.map(findings, &vulnerability_attrs(&1, repo.id, dependency_index, now))

    Repo.transaction(fn ->
      existing_vulns =
        Repo.all(
          from v in ProjectRepositoryVulnerability, where: v.project_repository_id == ^repo.id
        )

      if complete? do
        Repo.delete_all(
          from v in ProjectRepositoryVulnerability, where: v.project_repository_id == ^repo.id
        )
      else
        refreshed_keys = MapSet.new(vulnerability_attrs, &vulnerability_key/1)

        superseded_ids =
          for v <- existing_vulns, MapSet.member?(refreshed_keys, vulnerability_key(v)), do: v.id

        Repo.delete_all(from v in ProjectRepositoryVulnerability, where: v.id in ^superseded_ids)
      end

      Repo.delete_all(
        from d in ProjectRepositoryDependency, where: d.project_repository_id == ^repo.id
      )

      Repo.delete_all(from s in ProjectRepositoryScan, where: s.project_repository_id == ^repo.id)

      scan =
        Repo.insert!(%ProjectRepositoryScan{
          project_repository_id: repo.id,
          lock_file: Enum.map_join(files, ", ", &elem(&1, 0)),
          lock_file_hash: lock_hash(files),
          input_kind: "lockfile",
          completeness: to_string(evidence),
          resolution: %{"notes" => result.notes},
          coverage: result.scan,
          supply_checks: supply_checks,
          threat_intel: %{},
          totals: %{
            "packages" => length(result.dependencies),
            "findings" => length(findings),
            "block" => evaluation.counts.block,
            "review" => evaluation.counts.review,
            "allow" => evaluation.counts.allow
          },
          policy_decision: evaluation.overall,
          scanned_at: now
        })

      dependency_rows =
        Enum.map(result.dependencies, fn d ->
          %{
            project_repository_id: repo.id,
            scan_id: scan.id,
            name: d.name,
            version: d.version,
            ecosystem: Osv.ecosystem_name(d.ecosystem),
            dependency_type: d.type,
            direct: d.direct,
            depth: d.depth,
            depends_on: d.depends_on,
            parents: d.parents,
            ambiguous: false,
            scan_status: "scanned",
            manifest_file: d.file,
            inserted_at: now,
            updated_at: now
          }
        end)

      Repo.insert_all(ProjectRepositoryDependency, dependency_rows)

      if vulnerability_attrs != [] do
        Repo.insert_all(ProjectRepositoryVulnerability, vulnerability_attrs)
      end

      # Everything the repository has now, including rows kept from an earlier complete scan.
      all_vulns =
        Repo.all(
          from v in ProjectRepositoryVulnerability, where: v.project_repository_id == ^repo.id
        )

      # "incomplete": the scan could not cover everything; known CVEs are still listed.
      status =
        cond do
          complete? and all_vulns != [] -> "vulnerable"
          complete? -> "clean"
          all_vulns != [] -> "incomplete"
          true -> "unverified"
        end

      update_repo_scan_results(repo.id, %{
        scan_status: status,
        last_scanned_at: now,
        vulnerability_count: length(all_vulns),
        critical_vuln_count: Enum.count(all_vulns, &(&1.severity == "critical")),
        high_vuln_count: Enum.count(all_vulns, &(&1.severity == "high")),
        medium_vuln_count: Enum.count(all_vulns, &(&1.severity == "medium")),
        low_vuln_count: Enum.count(all_vulns, &(&1.severity == "low"))
      })
    end)

    vulnerability_attrs
  end

  defp vulnerability_key(v) do
    {v.ecosystem, v.package_name, v.package_version, v.osv_id}
  end

  defp parse_date(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  defp parse_date(_), do: nil

  defp vulnerability_attrs(row, repo_id, dependency_index, now) do
    dep = Map.get(dependency_index, {row["ecosystem"], row["package"], row["version"]}, %{})
    fixed = row["fixed_versions"] || []

    %{
      project_repository_id: repo_id,
      ecosystem: Osv.ecosystem_name(row["ecosystem"]),
      package_name: row["package"],
      package_version: row["version"],
      cve_id: row["cve"] || row["id"],
      osv_id: row["id"],
      severity: row["severity"] || "medium",
      summary: row["summary"] || "Vulnerability in #{row["package"]}",
      details: nil,
      fixed_version: List.first(fixed),
      fixed_versions: fixed,
      manifest_file: Map.get(dep, :file),
      references: [],
      cvss_score: row["cvss_score"],
      known_exploited: row["kev"] == "listed",
      kev_status: row["kev"],
      kev_due_date: parse_date(row["kev_due_date"]),
      epss_score: row["epss_score"],
      sources: row["sources"] || [],
      dependency_direct: Map.get(dep, :direct),
      dependency_depth: Map.get(dep, :depth),
      dependency_type: Map.get(dep, :type),
      policy_decision: row["decision"],
      matched_rule: row["matched_rule"],
      accepted_risk: row["accepted_risk"] == true,
      exception_id: row["exception"],
      decision_reasons: row["reasons"] || [],
      inserted_at: now,
      updated_at: now
    }
  end

  defp lock_hash(files) do
    files
    |> Enum.sort()
    |> Enum.map(fn {name, content} -> [name, content] end)
    |> :erlang.term_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp set_scan_status(repo_id, status) do
    ProjectRepository
    |> where([r], r.id == ^repo_id)
    |> Repo.update_all(set: [scan_status: status])
  end

  defp update_repo_scan_results(repo_id, attrs) do
    ProjectRepository
    |> where([r], r.id == ^repo_id)
    |> Repo.update_all(set: Map.to_list(attrs))

    Repo.get!(ProjectRepository, repo_id)
  end

  defp mark_scan_error(repo, error_msg) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    ProjectRepository
    |> where([r], r.id == ^repo.id)
    |> Repo.update_all(set: [scan_status: "error", last_scanned_at: now])

    Logger.warning("Repo scan error for #{repo.url}: #{error_msg}")
  end

  # ─── Domain Risk Recalculation ───────────────────────────────────────────────

  defp recalculate_affected_domain_risks(repo) do
    repo
    |> Ravner.Inventory.list_affected_domain_ids_for_repository()
    |> Enum.each(&Ravner.Governance.RiskScore.recalculate_for_domain/1)
  end
end
