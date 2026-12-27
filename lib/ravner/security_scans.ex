defmodule Ravner.SecurityScans do
  @moduledoc """
  The SecurityScans context.

  Manages on-demand security scans (Naabu, Nuclei) and their findings.
  """

  require Logger

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.Repo
  alias Ravner.SecurityScans.ScanFinding
  alias Ravner.SecurityScans.SecurityScan

  # Watchdog window: a running scan older than this is stale and no longer blocks a start.
  @stale_after_minutes 20
  @security_tools ["light_scan", "security_scan"]

  @doc """
  Starts a security scan unless one is already running for the domain.

  The domain row is locked for the duration of the check and insert, so two concurrent
  starts (UI, API, background job) cannot both pass the check. Returns
  `{:error, :already_running}` when a live scan exists. On success, subscribers of the
  domain are told so an open card shows the new scan without a reload.
  """
  @spec start_scan(map()) ::
          {:ok, SecurityScan.t()} | {:error, :already_running | Ecto.Changeset.t()}
  def start_scan(%{domain_id: domain_id} = attrs) do
    result =
      Repo.transaction(fn ->
        from(d in Domain, where: d.id == ^domain_id, lock: "FOR UPDATE")
        |> Repo.one()

        if live_security_scan_exists?(domain_id) do
          Repo.rollback(:already_running)
        else
          case create_scan(attrs) do
            {:ok, scan} -> scan
            {:error, changeset} -> Repo.rollback(changeset)
          end
        end
      end)

    case result do
      {:ok, scan} ->
        broadcast_scan_changed(domain_id)
        {:ok, scan}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp live_security_scan_exists?(domain_id) do
    stale_before = DateTime.add(DateTime.utc_now(), -@stale_after_minutes, :minute)

    SecurityScan
    |> where([s], s.domain_id == ^domain_id and s.status == "running")
    |> where([s], s.tool in ^@security_tools and s.inserted_at >= ^stale_before)
    |> Repo.exists?()
  end

  @doc """
  Creates a new security scan.
  """
  @spec create_scan(map()) :: {:ok, SecurityScan.t()} | {:error, Ecto.Changeset.t()}
  def create_scan(attrs) do
    %SecurityScan{}
    |> SecurityScan.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a security scan.
  """
  @spec update_scan(SecurityScan.t(), map()) ::
          {:ok, SecurityScan.t()} | {:error, Ecto.Changeset.t()}
  def update_scan(%SecurityScan{} = scan, attrs) do
    scan
    |> SecurityScan.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Gets a single security scan or returns `nil` if not found.
  """
  @spec get_scan(integer()) :: SecurityScan.t() | nil
  def get_scan(id) do
    Repo.get(SecurityScan, id)
  end

  @doc """
  Gets a single security scan, raising if not found.
  """
  @spec get_scan!(integer()) :: SecurityScan.t()
  def get_scan!(id) do
    SecurityScan
    |> Repo.get!(id)
    |> Repo.preload(:findings)
  end

  @doc """
  Lists security scans for a domain, ordered by most recent first.
  In "latest posture" mode, we primarily care about the most recent results.
  """
  @spec list_scans_for_domain(integer()) :: [SecurityScan.t()]
  def list_scans_for_domain(domain_id) do
    scans_query_for_domain(domain_id)
    |> Repo.all()
    |> Repo.preload(:findings)
  end

  @doc """
  Lists security scans for a domain as a stream-compatible query.
  Limits to the latest few scans to keep the UI clean.
  """
  @spec scans_query_for_domain(integer()) :: Ecto.Query.t()
  def scans_query_for_domain(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id)
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(5)
  end

  @doc """
  Marks scans that have been running for too long as failed.
  """
  @spec cleanup_stale_scans() :: {integer(), nil}
  def cleanup_stale_scans do
    # Deep scan budget: HTTP probe (~30s) + naabu (~5m) + nuclei (~8m) ≈ 14m worst case.
    # Watchdog gives a small grace window on top of that before forcing failure.
    timeout_ago = DateTime.add(DateTime.utc_now(), -20, :minute)

    SecurityScan
    |> where([s], s.status == "running" and s.inserted_at < ^timeout_ago)
    |> Repo.update_all(
      set: [
        status: "failed",
        error_message: "Scan timed out (running for > 20 minutes)",
        completed_at: DateTime.utc_now(),
        progress: 100
      ]
    )
  end

  @doc """
  Forces all running scans for a domain to fail.
  Used when a user wants to manually clear "hanging" scans.
  """
  @spec clear_running_scans(integer()) :: {integer(), nil}
  def clear_running_scans(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "running")
    |> Repo.update_all(
      set: [
        status: "failed",
        error_message: "Manually cancelled",
        completed_at: DateTime.utc_now(),
        progress: 100
      ]
    )
  end

  @security_tools ["security_scan", "light_scan", "naabu", "nuclei"]
  @breach_tools ["breach_lookup"]

  @doc """
  Deletes older completed scans while ensuring recent scans for each tool family
  (vulnerability scanners and breach lookups), active running scans, and every scan the
  phase merge still takes results from are preserved.

  Uses a single atomic query with subqueries to avoid race conditions where a scan
  might complete between the SELECT and DELETE operations.
  """
  @spec prune_old_scans(integer()) :: {integer(), nil}
  def prune_old_scans(domain_id) do
    # Subquery: IDs of running scans (protected from deletion)
    running_subquery =
      SecurityScan
      |> where(domain_id: ^domain_id, status: "running")
      |> select([s], s.id)

    # Subquery: top 5 recent completed security scans
    security_subquery =
      SecurityScan
      |> where(domain_id: ^domain_id, status: "completed")
      |> where([s], s.tool in @security_tools)
      |> order_by(desc: :inserted_at, desc: :id)
      |> limit(5)
      |> select([s], s.id)

    # Subquery: top 5 recent completed breach scans
    breach_subquery =
      SecurityScan
      |> where(domain_id: ^domain_id, status: "completed")
      |> where([s], s.tool in @breach_tools)
      |> order_by(desc: :inserted_at, desc: :id)
      |> limit(5)
      |> select([s], s.id)

    # Single atomic delete: exclude IDs from all three subqueries
    SecurityScan
    |> where(domain_id: ^domain_id)
    |> where([s], s.id not in subquery(running_subquery))
    |> where([s], s.id not in subquery(security_subquery))
    |> where([s], s.id not in subquery(breach_subquery))
    |> where([s], s.id not in ^displayed_scan_ids(domain_id))
    |> Repo.delete_all()
  end

  @doc """
  Creates a scan finding.
  """
  @spec create_finding(map()) :: {:ok, ScanFinding.t()} | {:error, Ecto.Changeset.t()}
  def create_finding(attrs) do
    %ScanFinding{}
    |> ScanFinding.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Inserts a batch of findings efficiently.

  Returns `{:ok, count}` on success or `{:error, reason}` on failure.
  Empty findings list returns `{:ok, 0}` without touching the database.
  """
  @spec create_findings_batch(integer(), [map()]) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def create_findings_batch(_scan_id, []), do: {:ok, 0}

  def create_findings_batch(scan_id, findings) when is_list(findings) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    entries =
      Enum.map(findings, fn f ->
        %{
          security_scan_id: scan_id,
          severity: f[:severity] || "info",
          title: f[:title],
          target: f[:target],
          detail: f[:detail],
          inserted_at: now,
          updated_at: now
        }
      end)

    case Repo.insert_all(ScanFinding, entries) do
      {count, _} when is_integer(count) ->
        {:ok, count}

      other ->
        Logger.error("Batch insert findings failed for scan #{scan_id}: #{inspect(other)}")
        {:error, :insert_failed}
    end
  rescue
    e in [Postgrex.Error, DBConnection.ConnectionError] ->
      Logger.error("Batch insert findings DB error for scan #{scan_id}: #{inspect(e)}")
      {:error, {:db_error, e}}
  end

  @doc """
  Lists findings for a security scan.
  """
  @spec list_findings_for_scan(integer()) :: [ScanFinding.t()]
  def list_findings_for_scan(scan_id) do
    ScanFinding
    |> where(security_scan_id: ^scan_id)
    |> order_by(desc: :severity, asc: :title)
    |> Repo.all()
  end

  @doc """
  Returns the most recent completed security or breach scan for a domain (with findings
  preloaded), or `nil` when no completed scan exists yet.
  """
  @spec latest_completed_scan(integer()) :: SecurityScan.t() | nil
  def latest_completed_scan(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "completed")
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> Repo.one()
    |> maybe_preload_findings()
  end

  @doc """
  Returns the most recent completed vulnerability/posture scan for a domain (excluding
  standalone dark web breach lookups), with findings preloaded.
  """
  @spec latest_security_scan(integer()) :: SecurityScan.t() | nil
  def latest_security_scan(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "completed")
    |> where([s], s.tool in @security_tools)
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> Repo.one()
    |> maybe_preload_findings()
  end

  @doc """
  Coverage map of the latest completed surface scan that recorded coverage, or `nil`.

  Only surface tools count, and scans without coverage (breach lookups, standalone
  naabu or nuclei runs, legacy scans) are skipped, so they cannot hide a measured
  CVE phase from risk scoring.
  """
  @spec latest_surface_coverage(integer()) :: map() | nil
  def latest_surface_coverage(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "completed")
    |> where([s], s.tool in @security_tools and not is_nil(s.coverage))
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> select([s], s.coverage)
    |> Repo.one()
  end

  @doc """
  Reliability and gaps of the latest completed surface scan, for display.

  Returns `nil` when no surface scan has completed. Otherwise a map with
  `:reliability`, `:mode`, `:completed_at` and `:gaps` (human-readable strings).
  Reads only the coverage columns, so it is cheap enough to call on every mount.
  """
  @spec scan_coverage_summary(integer()) :: map() | nil
  def scan_coverage_summary(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "completed")
    |> where([s], s.tool in @security_tools)
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> select([s], %{coverage: s.coverage, completed_at: s.completed_at})
    |> Repo.one()
    |> case do
      nil ->
        nil

      %{coverage: coverage, completed_at: at} ->
        %{
          reliability: Ravner.Scans.Coverage.reliability(coverage),
          mode: coverage && coverage["mode"],
          completed_at: at,
          gaps: Ravner.Scans.Coverage.gaps(coverage)
        }
    end
  end

  @doc """
  Status and error of the most recent surface scan, whatever its outcome, or `nil`.

  Lets the report say that the latest attempt failed even when an older scan completed.
  """
  @spec latest_surface_attempt(integer()) ::
          %{status: String.t(), error_message: String.t() | nil} | nil
  def latest_surface_attempt(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id)
    |> where([s], s.tool in @security_tools)
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> select([s], %{status: s.status, error_message: s.error_message})
    |> Repo.one()
  end

  @doc """
  Returns the most recent completed dark web breach scan for a domain, with findings preloaded.
  """
  @spec latest_breach_scan(integer()) :: SecurityScan.t() | nil
  def latest_breach_scan(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "completed")
    |> where([s], s.tool in @breach_tools)
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> Repo.one()
    |> maybe_preload_findings()
  end

  @doc """
  Returns combined findings from the latest security scan and latest breach scan for a domain,
  deduplicated and ordered by severity.
  """
  @spec list_all_active_findings_for_domain(integer()) :: [ScanFinding.t()]
  def list_all_active_findings_for_domain(domain_id) do
    sec_findings = surface_findings_for_domain(domain_id)
    breach_scan = latest_breach_scan(domain_id)

    breach_findings =
      if breach_scan && is_list(breach_scan.findings), do: breach_scan.findings, else: []

    (sec_findings ++ breach_findings)
    |> Enum.sort_by(fn f ->
      case f.severity do
        "critical" -> 0
        "high" -> 1
        "medium" -> 2
        "low" -> 3
        _ -> 4
      end
    end)
  end

  @doc """
  Returns the most recent running security scan for a domain, or `nil`.
  """
  @spec running_scan(integer()) :: SecurityScan.t() | nil
  def running_scan(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "running")
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> Repo.one()
  end

  @doc """
  Returns the most recent failed security scan for a domain, or `nil`. Used
  when there is no completed scan yet but a recent failure should still surface.
  """
  @spec latest_failed_scan(integer()) :: SecurityScan.t() | nil
  def latest_failed_scan(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "failed")
    |> order_by(desc: :inserted_at, desc: :id)
    |> limit(1)
    |> Repo.one()
  end

  @doc """
  Returns the canonical, deduplicated list of active security findings for a domain,
  combining:
  1. The latest completed domain surface scan (`light_scan` / `security_scan` / `nuclei` / `naabu`)
  2. The latest completed dark web breach scan (`breach_lookup`)
  3. Live repository vulnerabilities (`project_repository_vulnerabilities`) and active
     leaked secrets (`project_repository_secrets`) resolved via Application (M:N)
     or direct domain link. Unassigned project repositories are not included.

  Deduplication guarantees (ADR 0026):
  - Legacy `repo_sca` / `repo_secrets` shadow rows in `scan_findings` are ignored.
  - When both lockfile `repo_sca` and passive `osv_cve` report the same CVE/OSV ID,
    the higher-precision `repo_sca` finding is retained and the duplicate `osv_cve` is dropped.
  """
  @spec unified_findings_for_domain(Domain.t() | integer()) :: [map()]
  def unified_findings_for_domain(domain_id) when is_integer(domain_id) do
    case Repo.get(Domain, domain_id) do
      %Domain{} = domain -> unified_findings_for_domain(domain)
      nil -> list_all_active_findings_for_domain(domain_id)
    end
  end

  def unified_findings_for_domain(%Domain{} = domain) do
    resolved_repos = Ravner.Inventory.resolve_assigned_repositories_for_domain(domain)
    live_repo_findings = build_live_repository_findings(resolved_repos)

    repo_cve_ids = extract_cve_ids(live_repo_findings)

    surface_findings =
      domain.id
      |> list_all_active_findings_for_domain()
      |> Enum.reject(fn f ->
        detail = f.detail || %{}
        source = detail["source"]

        source in ["repo_sca", "repo_secrets"] or
          (source in ["osv.dev", "osv_cve"] and finding_matches_any_cve?(f, repo_cve_ids))
      end)

    (surface_findings ++ live_repo_findings)
    |> Enum.sort_by(&severity_rank(&1.severity))
  end

  @doc """
  Findings of project repositories assigned to no domain or application. No domain carries
  them, so portfolio and project totals add them separately.
  """
  @spec unassigned_repository_findings([integer()]) :: [map()]
  def unassigned_repository_findings(project_ids) do
    project_ids
    |> Ravner.Inventory.list_unassigned_project_repositories()
    |> Enum.map(&%{repository: &1, source: :project})
    |> build_live_repository_findings()
  end

  @doc "Open findings of one repository, whichever domain or application it belongs to."
  @spec repository_findings(struct()) :: [map()]
  def repository_findings(repository),
    do: build_live_repository_findings([%{repository: repository, source: :project}])

  @doc """
  What a domain page says about the unassigned repositories of its project.
  """
  @spec unassigned_repository_summary(Domain.t()) :: [map()]
  def unassigned_repository_summary(%Domain{project_id: nil}), do: []

  def unassigned_repository_summary(%Domain{project_id: project_id}) do
    for repo <- Ravner.Inventory.list_unassigned_project_repositories([project_id]) do
      {secrets, vulns} =
        [%{repository: repo, source: :project}]
        |> build_live_repository_findings()
        |> Enum.split_with(&(&1.detail["source"] == "repo_secrets"))

      %{
        repository: repo,
        scanned?: not is_nil(repo.last_scanned_at),
        vulnerabilities: Enum.frequencies_by(vulns, & &1.severity),
        secrets: length(secrets)
      }
    end
  end

  defp build_live_repository_findings(resolved_repos) do
    resolved_repos
    |> Enum.flat_map(fn %{repository: repo, source: source} ->
      vulns =
        repo.id
        |> Ravner.Inventory.list_repository_vulnerabilities()
        |> Enum.map(&repo_vuln_to_finding(&1, repo, source))

      secrets =
        repo.id
        |> Ravner.Inventory.list_repository_secrets(status: "active")
        |> Enum.map(&repo_secret_to_finding(&1, repo, source))

      vulns ++ secrets
    end)
    |> Enum.uniq_by(&live_repo_dedup_key/1)
  end

  defp live_repo_dedup_key(%{detail: %{"source" => "repo_sca"} = d}) do
    {:repo_sca, d["repository_id"], d["cve"] || d["osv_id"], d["tech"], d["version"]}
  end

  defp live_repo_dedup_key(%{detail: %{"source" => "repo_secrets"} = d}) do
    {:repo_secrets, d["repository_id"], d["rule_id"], d["file_path"], d["line_number"]}
  end

  defp live_repo_dedup_key(finding), do: finding.id

  defp repo_vuln_to_finding(vuln, repo, source) do
    %{
      id: "repo-vuln-#{vuln.id}",
      severity: vuln.severity || "medium",
      title:
        "#{vuln.cve_id || vuln.osv_id} — #{vuln.package_name} v#{vuln.package_version} (#{vuln.ecosystem}): #{vuln.summary}",
      target: repo.url,
      detail: %{
        "source" => "repo_sca",
        "repo_source" => to_string(source),
        "cve" => vuln.cve_id,
        "osv_id" => vuln.osv_id,
        "tech" => vuln.package_name,
        "version" => vuln.package_version,
        "ecosystem" => vuln.ecosystem,
        "summary" => vuln.summary,
        "fixed_version" => vuln.fixed_version,
        "manifest_file" => vuln.manifest_file,
        "references" => vuln.references || [],
        "repository_id" => repo.id,
        "repository_url" => repo.url
      }
    }
  end

  defp repo_secret_to_finding(secret, repo, source) do
    %{
      id: "repo-secret-#{secret.id}",
      severity: secret.severity || "critical",
      title: "Exposed Secret (#{secret.rule_name}): #{secret.file_path}:#{secret.line_number}",
      target: repo.url,
      detail: %{
        "source" => "repo_secrets",
        "repo_source" => to_string(source),
        "rule_id" => secret.rule_id,
        "rule_name" => secret.rule_name,
        "file_path" => secret.file_path,
        "line_number" => secret.line_number,
        "masked_value" => secret.masked_value,
        "repository_id" => repo.id,
        "repository_url" => repo.url
      }
    }
  end

  defp extract_cve_ids(findings) do
    findings
    |> Enum.flat_map(fn f ->
      d = f.detail || %{}
      [d["cve"], d["osv_id"]] |> Enum.filter(&is_binary/1) |> Enum.map(&String.upcase/1)
    end)
    |> MapSet.new()
  end

  defp finding_matches_any_cve?(finding, cve_ids) do
    if MapSet.size(cve_ids) == 0 do
      false
    else
      d = finding.detail || %{}

      candidates =
        [d["cve"], d["osv_id"] | List.wrap(d["aliases"])]
        |> Enum.filter(&is_binary/1)
        |> Enum.map(&String.upcase/1)

      Enum.any?(candidates, &MapSet.member?(cve_ids, &1))
    end
  end

  defp severity_rank("critical"), do: 0
  defp severity_rank("high"), do: 1
  defp severity_rank("medium"), do: 2
  defp severity_rank("low"), do: 3
  defp severity_rank(_), do: 4

  @doc """
  Returns severity counts for active findings across the domain's latest surface scan,
  breach scan, and live resolved repository vulnerabilities/secrets (deduplicated).
  Always returns the five buckets so the badge row stays consistent.
  """
  @spec severity_counts_for_domain(integer()) ::
          %{
            critical: non_neg_integer(),
            high: non_neg_integer(),
            medium: non_neg_integer(),
            low: non_neg_integer(),
            info: non_neg_integer()
          }
  def severity_counts_for_domain(domain_id) do
    base = %{critical: 0, high: 0, medium: 0, low: 0, info: 0}
    findings = unified_findings_for_domain(domain_id)

    Enum.reduce(findings, base, fn finding, acc ->
      case finding.severity do
        "critical" -> Map.update!(acc, :critical, &(&1 + 1))
        "high" -> Map.update!(acc, :high, &(&1 + 1))
        "medium" -> Map.update!(acc, :medium, &(&1 + 1))
        "low" -> Map.update!(acc, :low, &(&1 + 1))
        "info" -> Map.update!(acc, :info, &(&1 + 1))
        _ -> acc
      end
    end)
  end

  @doc """
  Surface findings merged across retained completed scans, phase by phase.

  For each phase, the newest scan that measured it (coverage status `ok`) decides that
  phase's findings. A later scan that skipped, errored or did not run a phase does not
  remove that phase's earlier results, and what such a newer run did find is added to
  them. Scans recorded before coverage tracking are used only for phases no measured
  scan covers.
  """
  @spec surface_findings_for_domain(integer()) :: [ScanFinding.t()]
  def surface_findings_for_domain(domain_id) do
    scans = completed_surface_scans(domain_id)

    scans
    |> findings_by_phase()
    |> Enum.flat_map(fn {phase, pairs} ->
      scans |> shown_pairs(pairs, phase) |> Enum.map(&elem(&1, 1))
    end)
  end

  # Scans the phase merge takes results from, clean ones included. Retention keeps them.
  defp displayed_scan_ids(domain_id) do
    scans = completed_surface_scans(domain_id)
    by_phase = findings_by_phase(scans)

    (Map.keys(by_phase) ++ Enum.flat_map(scans, &Map.keys(measured_phases(&1))))
    |> Enum.uniq()
    |> Enum.flat_map(fn phase ->
      pairs = Map.get(by_phase, phase, [])
      added = for {scan, _} <- shown_pairs(scans, pairs, phase), do: scan.id
      [winning_scan(scans, pairs, phase) | added]
    end)
    |> Enum.uniq()
  end

  # The winning scan's findings, plus those of newer runs that did not complete the check:
  # an incomplete run can add a finding but never remove one. `scans` is newest first.
  defp shown_pairs(_scans, [], _phase), do: []

  defp shown_pairs(scans, pairs, phase) do
    winner = winning_scan(scans, pairs, phase)
    newer = scans |> Enum.take_while(&(&1.id != winner)) |> MapSet.new(& &1.id)
    {won, rest} = Enum.split_with(pairs, fn {scan, _} -> scan.id == winner end)
    known = MapSet.new(won, &finding_key/1)

    added =
      rest
      |> Enum.filter(fn {scan, _} -> scan.id in newer end)
      |> Enum.uniq_by(&finding_key/1)
      |> Enum.reject(&(finding_key(&1) in known))

    won ++ added
  end

  defp finding_key({_scan, finding}), do: {finding.title, finding.target}

  defp findings_by_phase(scans) do
    scans
    |> Enum.flat_map(fn scan -> Enum.map(scan.findings, &{scan, &1}) end)
    |> Enum.group_by(fn {_scan, finding} -> finding_phase(finding) end)
  end

  # No limit: prune_old_scans/1 bounds the set, and a scan it kept must stay visible.
  # The alias check belongs here only: it is a result, but not a security scan.
  defp completed_surface_scans(domain_id) do
    SecurityScan
    |> where(domain_id: ^domain_id, status: "completed")
    |> where([s], s.tool in ^["alias_check" | @security_tools])
    |> order_by(desc: :inserted_at, desc: :id)
    |> Repo.all()
    |> Repo.preload([:findings], in_parallel: false)
  end

  # Newest scan that measured the phase; otherwise the newest scan that reported it at all.
  defp winning_scan(scans, pairs, phase) do
    measured = Enum.find(scans, &phase_measured?(&1, phase))

    case measured do
      %{id: id} ->
        id

      nil ->
        {newest, _} = Enum.max_by(pairs, fn {scan, _} -> {scan.inserted_at, scan.id} end)
        newest.id
    end
  end

  defp phase_measured?(%SecurityScan{coverage: %{"phases" => phases}}, phase)
       when is_map(phases) do
    get_in(phases, [phase, "status"]) == "ok"
  end

  defp phase_measured?(_scan, _phase), do: false

  @finding_phases %{
    "osv.dev" => "cve",
    "osv_cve" => "cve",
    "tls_audit" => "tls_headers",
    "headers_audit" => "tls_headers",
    "port_probe" => "port_probe",
    "curated_probes" => "curated_probes",
    "mail_audit" => "mail",
    "alias_audit" => "dns_alias",
    "security_txt" => "security_txt",
    "katana" => "http_probe",
    "naabu" => "naabu"
  }

  @doc false
  def finding_phase(%ScanFinding{detail: %{"source" => source}}) do
    Map.get(@finding_phases, source, "scanner")
  end

  def finding_phase(_finding), do: "scanner"

  @doc """
  For each measured check, the time of the newest scan whose result is shown for it.
  Returns `[{phase, inserted_at, mode}]` sorted by phase name. `mode` is the scan mode
  (`"light"` or `"heavy"`), or `nil` for scans recorded without coverage.
  """
  @spec phase_sources_for_domain(integer()) ::
          [{String.t(), NaiveDateTime.t() | DateTime.t(), String.t() | nil}]
  def phase_sources_for_domain(domain_id) do
    scans = completed_surface_scans(domain_id)

    scans
    |> Enum.flat_map(&Map.keys(measured_phases(&1)))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.flat_map(fn phase ->
      case Enum.find(scans, &phase_measured?(&1, phase)) do
        nil -> []
        scan -> [{phase, scan.inserted_at, scan_mode(scan)}]
      end
    end)
  end

  defp scan_mode(%SecurityScan{coverage: %{"mode" => mode}}), do: mode
  defp scan_mode(_scan), do: nil

  defp measured_phases(%SecurityScan{coverage: %{"phases" => phases}}) when is_map(phases) do
    for {phase, %{"status" => "ok"}} <- phases, into: %{}, do: {phase, true}
  end

  defp measured_phases(_scan), do: %{}

  @doc """
  Mail record and security.txt results of every scannable apex domain. A domain counts as
  checked only when a scan actually ran that check.
  """
  @spec external_check_results() :: [map()]
  def external_check_results do
    Domain
    |> where([d], d.type == :domain and d.lifecycle_state in ^Domain.scannable_states())
    |> order_by([d], asc: d.name)
    |> select([d], {d.id, d.name})
    |> Repo.all()
    |> Enum.map(fn {id, name} ->
      phases = id |> phase_sources_for_domain() |> Enum.map(&elem(&1, 0))
      by_source = id |> surface_findings_for_domain() |> Enum.group_by(& &1.detail["source"])

      %{
        id: id,
        name: name,
        mail_checked?: "mail" in phases,
        mail: Map.get(by_source, "mail_audit", []),
        disclosure_checked?: "security_txt" in phases,
        disclosure_missing?: Map.has_key?(by_source, "security_txt")
      }
    end)
  end

  @doc """
  Findings shown on the security posture card: merged surface results plus repository
  findings. Breach findings have their own card and are left out.
  """
  @spec card_findings_for_domain(integer()) :: [map()]
  def card_findings_for_domain(domain_id) do
    domain_id
    |> unified_findings_for_domain()
    |> Enum.reject(&(&1.detail && &1.detail["source"] == "hudson_rock"))
  end

  @doc """
  Number of repository findings (dependency CVEs and secrets from linked repositories).

  They are part of the unified totals but not of the latest surface scan.
  """
  @spec repository_finding_count(integer()) :: non_neg_integer()
  def repository_finding_count(domain_id) do
    domain_id
    |> unified_findings_for_domain()
    |> Enum.count(&(&1.detail["source"] in ["repo_sca", "repo_secrets"]))
  end

  defp maybe_preload_findings(nil), do: nil

  defp maybe_preload_findings(%SecurityScan{} = scan),
    do: Repo.preload(scan, [:findings], in_parallel: false)

  @doc """
  Counts findings grouped by severity for a given scan.
  """
  @spec count_findings_by_severity(integer()) :: %{String.t() => integer()}
  def count_findings_by_severity(scan_id) do
    ScanFinding
    |> where(security_scan_id: ^scan_id)
    |> group_by([f], f.severity)
    |> select([f], {f.severity, count(f.id)})
    |> Repo.all()
    |> Map.new(fn {severity, count} -> {severity || "info", count} end)
  end

  @doc """
  Parses Naabu JSON output into a list of finding attributes.
  """
  @spec parse_naabu_output(String.t()) :: [map()]
  def parse_naabu_output(raw_output) when is_binary(raw_output) do
    raw_output
    |> String.split("\n")
    |> Enum.reject(&(&1 == ""))
    |> Enum.flat_map(fn line ->
      case Jason.decode(line) do
        {:ok, %{"port" => port, "ip" => ip} = data} ->
          host = Map.get(data, "host", ip)

          [
            %{
              severity: "info",
              title: "Open port #{port} on #{host}",
              target: "#{host}:#{port}",
              detail: %{
                "port" => port,
                "ip" => ip,
                "host" => host
              }
            }
          ]

        _ ->
          []
      end
    end)
    |> Enum.uniq_by(& &1.target)
  end

  def parse_naabu_output(_), do: []

  @doc """
  Parses Nuclei JSONL output into a list of finding attributes.
  """
  @spec parse_nuclei_output(String.t()) :: [map()]
  def parse_nuclei_output(raw_output) when is_binary(raw_output) do
    raw_output
    |> String.split("\n")
    |> Enum.reject(&(&1 == ""))
    |> Enum.flat_map(fn line ->
      case Jason.decode(line) do
        {:ok, data} ->
          severity = String.downcase(Map.get(data, "info", %{})["severity"] || "info")

          [
            %{
              severity: severity,
              title: get_in(data, ["info", "name"]) || "Unknown finding",
              target: data["host"] || data["matched-at"] || "unknown",
              detail: %{
                "template-id" => data["template-id"],
                "template" => get_in(data, ["info", "tags"]),
                "matched-at" => data["matched-at"],
                "curl-command" => data["curl-command"],
                "description" => get_in(data, ["info", "description"]),
                "reference" => get_in(data, ["info", "reference"]),
                "type" => data["type"],
                "ip" => data["ip"]
              }
            }
          ]

        _ ->
          []
      end
    end)
  end

  def parse_nuclei_output(_), do: []

  @doc """
  Deletes a security scan and all its findings.
  """
  @spec delete_scan(SecurityScan.t()) :: {:ok, SecurityScan.t()} | {:error, Ecto.Changeset.t()}
  def delete_scan(%SecurityScan{} = scan) do
    with {:ok, deleted} <- Repo.delete(scan) do
      # Deleting a scan changes the findings behind risk and the card: keep them in step.
      Ravner.Governance.RiskScore.recalculate_for_domain(scan.domain_id)
      broadcast_scan_changed(scan.domain_id)
      {:ok, deleted}
    end
  end

  @doc """
  Notifies LiveViews showing `domain_id` that its security scan state changed
  (completed, failed or deleted), whichever process ran the scan.
  """
  @spec broadcast_scan_changed(integer()) :: :ok | {:error, term()}
  def broadcast_scan_changed(domain_id) do
    Phoenix.PubSub.broadcast(
      Ravner.PubSub,
      "security_scan:domain:#{domain_id}",
      {:security_scan_changed, domain_id}
    )
  end

  @doc """
  Computes portfolio-wide security posture and threat intelligence summary.
  Aggregates active findings across each domain's latest completed security
  and breach scans.
  """
  @spec portfolio_security_summary(keyword()) :: %{
          scanned_domains_count: non_neg_integer(),
          domains_total: non_neg_integer(),
          critical: non_neg_integer(),
          high: non_neg_integer(),
          medium: non_neg_integer(),
          low: non_neg_integer(),
          info: non_neg_integer(),
          total_findings: non_neg_integer(),
          domains_at_risk_count: non_neg_integer(),
          exposed_secrets_count: non_neg_integer(),
          breach_findings_count: non_neg_integer(),
          top_vulnerable_domains: [map()],
          recent_critical_findings: [map()]
        }
  def portfolio_security_summary(opts \\ []) do
    scannable_states = Keyword.get(opts, :lifecycle_states, Domain.scannable_states())

    domain_filter =
      cond do
        brand_id = opts[:brand_id] ->
          from(d in Domain,
            where: d.brand_id == ^brand_id and d.lifecycle_state in ^scannable_states,
            select: d.id
          )

        org_id = opts[:organization_id] ->
          from(d in Domain,
            where: d.organization_id == ^org_id and d.lifecycle_state in ^scannable_states,
            select: d.id
          )

        true ->
          from(d in Domain,
            where: d.lifecycle_state in ^scannable_states,
            select: d.id
          )
      end

    domain_filter =
      case opts[:domain_ids] do
        domain_ids when is_list(domain_ids) -> where(domain_filter, [d], d.id in ^domain_ids)
        _ -> domain_filter
      end

    domain_ids = domain_filter |> order_by([d], asc: d.id) |> Repo.all()

    # One canonical set per domain (the same one the domain card and report use), so every
    # surface that summarises the portfolio reports the same findings.
    {per_domain_full, _seen} =
      Enum.map_reduce(domain_ids, MapSet.new(), fn id, seen ->
        full = unified_findings_for_domain(id)
        fresh = Enum.reject(full, &MapSet.member?(seen, &1.id))

        {{id, full, fresh}, MapSet.union(seen, MapSet.new(full, & &1.id))}
      end)

    # Per-domain views (risk, ranking) keep each domain's full set, as its card does.
    full_per_domain = for {id, full, _fresh} <- per_domain_full, full != [], do: {id, full}

    # Totals count a repository shared by several domains once, in the first domain listing it.
    unique_per_domain = for {id, _full, fresh} <- per_domain_full, fresh != [], do: {id, fresh}

    build_portfolio_summary(
      unique_per_domain ++ unassigned_per_project(domain_ids),
      full_per_domain,
      domain_ids
    )
  end

  # Unassigned repositories of the projects behind these domains, each counted once.
  defp unassigned_per_project(domain_ids) do
    from(d in Domain,
      where: d.id in ^domain_ids and not is_nil(d.project_id),
      distinct: true,
      select: d.project_id
    )
    |> Repo.all()
    |> Enum.map(&{{:project, &1}, unassigned_repository_findings([&1])})
    |> Enum.reject(fn {_owner, findings} -> findings == [] end)
  end

  # Where a finding is shown: on its domain, or on the project of an unassigned repository.
  defp finding_owner({:project, project_id}, _domain_names) do
    name =
      from(p in Ravner.Inventory.Project, where: p.id == ^project_id, select: p.name)
      |> Repo.one()

    %{domain_id: nil, project_id: project_id, domain_name: "#{name} (unassigned repository)"}
  end

  defp finding_owner(domain_id, domain_names),
    do: %{domain_id: domain_id, project_id: nil, domain_name: Map.get(domain_names, domain_id)}

  defp build_portfolio_summary(unique_per_domain, full_per_domain, domain_ids) do
    all = for {id, findings} <- unique_per_domain, f <- findings, do: {id, f}

    counts = Enum.frequencies_by(all, fn {_id, f} -> severity_key(f) end)
    count = fn key -> Map.get(counts, key, 0) end

    names =
      case Enum.map(full_per_domain, &elem(&1, 0)) do
        [] ->
          %{}

        ids ->
          from(d in Domain, where: d.id in ^ids, select: {d.id, d.name})
          |> Repo.all()
          |> Map.new()
      end

    scanned_domains_count =
      from(s in SecurityScan,
        where:
          s.domain_id in ^domain_ids and s.status == "completed" and s.tool in @security_tools,
        select: count(s.domain_id, :distinct)
      )
      |> Repo.one() || 0

    breach_findings_count =
      from(s in SecurityScan,
        where: s.domain_id in ^domain_ids and s.status == "completed" and s.tool in @breach_tools,
        distinct: s.domain_id,
        order_by: [asc: s.domain_id, desc: s.inserted_at, desc: s.id],
        select: s.id
      )
      |> Repo.all()
      |> case do
        [] ->
          0

        ids ->
          from(f in ScanFinding, where: f.security_scan_id in ^ids, select: count(f.id))
          |> Repo.one() || 0
      end

    top_vulnerable_domains =
      full_per_domain
      |> Enum.map(fn {id, findings} ->
        sevs = Enum.map(findings, &severity_key/1)

        %{
          domain_id: id,
          domain_name: Map.get(names, id),
          critical_count: Enum.count(sevs, &(&1 == "critical")),
          high_count: Enum.count(sevs, &(&1 == "high")),
          medium_count: Enum.count(sevs, &(&1 == "medium")),
          risk_weight: Enum.sum(Enum.map(sevs, &risk_weight/1))
        }
      end)
      |> Enum.filter(&(&1.risk_weight > 0))
      |> Enum.sort_by(& &1.risk_weight, :desc)
      |> Enum.take(10)

    recent_critical_findings =
      all
      |> Enum.filter(fn {_id, f} -> severity_key(f) in ["critical", "high"] end)
      |> Enum.sort_by(fn {_id, f} -> {severity_rank_key(f), -inserted_ts(f)} end)
      |> Enum.take(8)
      |> Enum.map(fn {owner, f} ->
        Map.merge(finding_owner(owner, names), %{
          id: f.id,
          title: f.title,
          severity: f.severity,
          target: Map.get(f, :target),
          inserted_at: Map.get(f, :inserted_at)
        })
      end)

    %{
      scanned_domains_count: scanned_domains_count,
      domains_total: length(domain_ids),
      critical: count.("critical"),
      high: count.("high"),
      medium: count.("medium"),
      low: count.("low"),
      info: count.("info"),
      total_findings: length(all),
      domains_at_risk_count:
        Enum.count(full_per_domain, fn {_id, fs} ->
          Enum.any?(fs, &(severity_key(&1) in ["critical", "high"]))
        end),
      exposed_secrets_count: Enum.count(all, fn {_id, f} -> exposed_secret?(f) end),
      breach_findings_count: breach_findings_count,
      top_vulnerable_domains: top_vulnerable_domains,
      recent_critical_findings: recent_critical_findings
    }
  end

  defp severity_key(f), do: String.downcase(to_string(f.severity || "info"))

  defp severity_rank_key(f),
    do: Enum.find_index(["critical", "high"], &(&1 == severity_key(f))) || 9

  defp risk_weight("critical"), do: 10
  defp risk_weight("high"), do: 5
  defp risk_weight("medium"), do: 1
  defp risk_weight(_), do: 0

  defp inserted_ts(f) do
    case Map.get(f, :inserted_at) do
      %DateTime{} = dt -> DateTime.to_unix(dt)
      %NaiveDateTime{} = ndt -> ndt |> DateTime.from_naive!("Etc/UTC") |> DateTime.to_unix()
      _ -> 0
    end
  end

  # Repository secrets are identified by their source. Surface exposures (.env, .git) are
  # still matched by title until the probes carry an explicit kind.
  defp exposed_secret?(f) do
    (f.detail || %{})["source"] == "repo_secrets" or
      String.match?(f.title || "", ~r/exposed|secret|\.env|\.git/i)
  end

  @doc """
  Lists all vulnerabilities detected for a specific project repository,
  ordered by severity (critical first) then package name.
  """
  @spec list_repository_vulnerabilities(integer()) ::
          [Ravner.Scans.ProjectRepositoryVulnerability.t()]
  def list_repository_vulnerabilities(repository_id) do
    alias Ravner.Scans.ProjectRepositoryVulnerability

    ProjectRepositoryVulnerability
    |> where([v], v.project_repository_id == ^repository_id)
    |> order_by([v], [
      fragment(
        "CASE ? WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'medium' THEN 2 WHEN 'low' THEN 3 ELSE 4 END",
        v.severity
      ),
      asc: v.package_name
    ])
    |> Repo.all()
  end

  @doc """
  Lists all vulnerabilities detected across all repositories linked to a domain.
  """
  @spec list_vulnerabilities_for_domain_repositories(integer()) ::
          [Ravner.Scans.ProjectRepositoryVulnerability.t()]
  def list_vulnerabilities_for_domain_repositories(domain_id) do
    alias Ravner.Inventory.ProjectRepository
    alias Ravner.Scans.ProjectRepositoryVulnerability

    from(v in ProjectRepositoryVulnerability,
      join: r in ProjectRepository,
      on: v.project_repository_id == r.id,
      where: r.domain_id == ^domain_id,
      preload: [project_repository: r],
      order_by: [
        fragment(
          "CASE ? WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'medium' THEN 2 WHEN 'low' THEN 3 ELSE 4 END",
          v.severity
        ),
        asc: v.package_name
      ]
    )
    |> Repo.all()
  end

  @doc """
  Starts an asynchronous security scan for a domain via `Ravner.Scans.SecurityRunner`.
  """
  @spec run_security_scan(integer(), pid() | nil, integer() | nil, :light | :heavy | nil) ::
          {:ok, SecurityScan.t()} | {:error, String.t()}
  defdelegate run_security_scan(domain_id, liveview_pid, user_id \\ nil, mode \\ nil),
    to: Ravner.Scans.SecurityRunner

  @doc """
  Starts an asynchronous breach/infostealer scan for a domain via `Ravner.Scans.SecurityRunner`.
  """
  @spec run_breach_scan(integer(), pid() | nil, integer() | nil) ::
          {:ok, SecurityScan.t()} | {:error, String.t()}
  defdelegate run_breach_scan(domain_id, liveview_pid, user_id \\ nil),
    to: Ravner.Scans.SecurityRunner
end
