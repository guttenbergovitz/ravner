defmodule Ravner.Governance.RiskScore do
  @moduledoc """
  Domain and project posture score. Delegates the weighting to
  `Ravner.Governance.Scoring`, so a domain without a repository and a
  repository scan use the same weight table.

  Inputs are measured or unmeasured. A `nil` value means the dimension was not
  measured: it deducts nothing and lowers `coverage`. It never counts as clean.
  See `Ravner.Governance.Scoring` for the weights and the incomplete-data cap.
  """

  import Ecto.Query

  alias Ravner.Repo
  alias Ravner.Domains.{Domain, DomainMetadata}
  alias Ravner.Governance.Scoring
  alias Ravner.Inventory.ProjectRepository
  alias Ravner.Scans.ProjectRepositorySecret
  alias Ravner.Scans.Coverage

  @type risk_result :: %{
          overall_score: integer() | nil,
          grade: String.t(),
          coverage: float(),
          incomplete?: boolean(),
          measured: [atom()],
          unmeasured: [atom()],
          deductions: %{
            vulnerabilities: integer(),
            secrets: integer(),
            ssl: integer(),
            headers: integer(),
            uptime: integer(),
            ports: integer()
          },
          drivers: [String.t()]
        }

  @not_applicable %{
    overall_score: nil,
    grade: "N/A",
    coverage: 0.0,
    incomplete?: false,
    measured: [],
    unmeasured: Scoring.dimensions(),
    deductions: %{vulnerabilities: 0, secrets: 0, ssl: 0, headers: 0, uptime: 0, ports: 0},
    drivers: []
  }

  # ── Public API ─────────────────────────────────────────────────────────────

  @doc """
  Scores raw metrics. A key that is absent or `nil` marks its dimension as
  unmeasured.

    * `:critical_vulns`, `:high_vulns`, `:medium_vulns` (integers)
    * `:active_secrets` (integer)
    * `:ssl_days_remaining` (integer or nil), `:ssl_expired?` (boolean)
    * `:security_headers` (map)
    * `:uptime_ratio` (float or nil), `:is_up` (boolean or nil)
    * `:open_ports` (list of integers)
  """
  @spec calculate(map() | keyword()) :: risk_result()
  def calculate(input) do
    data = normalize_input(input)

    Scoring.score(%{
      vulnerabilities: vulnerability_input(data),
      secrets: Map.get(data, :active_secrets),
      ssl: ssl_input(data),
      headers: Map.get(data, :security_headers),
      uptime: uptime_input(data),
      ports: Map.get(data, :open_ports)
    })
    |> to_result()
  end

  @doc """
  Recalculates the score for a domain from its metadata, attached repositories
  and security findings, and persists it into `domain_metadata`.
  """
  @spec recalculate_for_domain(integer() | Domain.t()) :: {:ok, risk_result()} | {:error, term()}
  def recalculate_for_domain(domain_or_id)

  def recalculate_for_domain(domain_id) when is_integer(domain_id) do
    case Repo.get(Domain, domain_id) do
      nil -> {:error, :domain_not_found}
      domain -> recalculate_for_domain(domain)
    end
  end

  def recalculate_for_domain(%Domain{} = domain) do
    if Domain.hide_scoring?(domain) do
      result =
        Map.put(@not_applicable, :drivers, [
          "Risk scoring not applicable for #{domain.lifecycle_state} domains."
        ])

      persist(domain.id, result)
      {:ok, result}
    else
      recalculate_for_domain_internal(domain)
    end
  end

  @doc """
  Aggregated posture across every domain and repository of a project.
  """
  @spec calculate_for_project(integer()) :: risk_result()
  def calculate_for_project(project_id) when is_integer(project_id) do
    repos = ProjectRepository |> where(project_id: ^project_id) |> Repo.all()
    domain_ids = Domain |> where(project_id: ^project_id) |> select([d], d.id) |> Repo.all()

    # Domains do not carry unassigned repositories, so the project adds them here.
    domain_findings =
      list_project_domain_vuln_findings(domain_ids) ++
        vuln_findings(Ravner.SecurityScans.unassigned_repository_findings([project_id]))

    metas = fetch_domain_metas(domain_ids)

    if project_has_readings?(metas, repos, domain_findings) do
      counts = count_by_severity(domain_findings)

      sca_measured? = repos_sca_measured?(repos)

      vuln_measured? =
        sca_measured? or Enum.any?(domain_ids, &vuln_coverage_measured?/1) or
          domain_findings != []

      secrets = secrets_input(repos)

      calculate(%{
        critical_vulns: if(vuln_measured?, do: counts.critical),
        high_vulns: if(vuln_measured?, do: counts.high),
        medium_vulns: if(vuln_measured?, do: counts.medium),
        active_secrets: secrets,
        ssl_days_remaining: min_ssl_days(metas),
        security_headers: combined_headers(metas),
        is_up: combined_up(metas),
        open_ports: combined_ports(metas)
      })
    else
      Map.put(@not_applicable, :drivers, [
        "No scans or probes have been recorded yet — project posture pending initial scan."
      ])
    end
  end

  @doc """
  Checks whether metadata, repositories or findings contain any recorded
  reading. `false` means nothing has been scanned yet.
  """
  @spec has_readings?(DomainMetadata.t() | nil, [ProjectRepository.t()], [term()]) :: boolean()
  def has_readings?(meta, repos \\ [], findings \\ []) do
    meta_has_readings?(meta) or any_repo_readings?(repos) or findings != []
  end

  @doc "Converts a 0–100 score into a letter grade (A+ through F). `nil` gives N/A."
  @spec score_to_grade(integer() | nil) :: String.t()
  def score_to_grade(nil), do: "N/A"
  def score_to_grade(score) when is_integer(score), do: Scoring.letter(score)

  @doc "Status tone for a risk grade, for `RavnerWeb.DS.status_badge`."
  @spec tone(String.t()) :: :success | :info | :warning | :danger | :neutral
  def tone(grade) when grade in ["A+", "A"], do: :success
  def tone("B"), do: :info
  def tone(grade) when grade in ["C", "D"], do: :warning
  def tone("F"), do: :danger
  def tone(_), do: :neutral

  # ── Domain path ────────────────────────────────────────────────────────────

  # A zero vulnerability count is a measurement only when the latest completed surface
  # scan recorded a successful critical phase. Scans from before coverage tracking
  # (coverage NULL) do not count: their zero was never checked.
  defp vuln_coverage_measured?(domain_id) do
    domain_id
    |> Ravner.SecurityScans.latest_surface_coverage()
    |> Coverage.vulnerabilities_measured?()
  end

  defp recalculate_for_domain_internal(%Domain{} = domain) do
    meta =
      Repo.get_by(DomainMetadata, domain_id: domain.id) || %DomainMetadata{domain_id: domain.id}

    repos =
      domain
      |> Ravner.Inventory.resolve_assigned_repositories_for_domain()
      |> Enum.map(& &1.repository)

    findings = domain_vuln_findings(domain.id)

    if has_readings?(meta, repos, findings) do
      sca_measured? = repos_sca_measured?(repos)
      vuln_measured? = sca_measured? or vuln_coverage_measured?(domain.id) or findings != []

      counts = count_by_severity(findings)

      input = %{
        critical_vulns: if(vuln_measured?, do: counts.critical),
        high_vulns: if(vuln_measured?, do: counts.high),
        medium_vulns: if(vuln_measured?, do: counts.medium),
        active_secrets: secrets_input(repos),
        ssl_days_remaining: meta.ssl_days_remaining,
        security_headers: if(headers_measured?(meta), do: meta.security_headers || %{}),
        is_up: meta.is_up,
        open_ports: if(ports_measured?(meta), do: meta.open_ports || [])
      }

      result = calculate(input)
      persist(domain.id, result)
      {:ok, result}
    else
      result =
        Map.put(@not_applicable, :drivers, [
          "No scans or probes have been recorded yet — cyber risk scoring pending initial scan."
        ])

      persist(domain.id, result)
      {:ok, result}
    end
  end

  defp persist(domain_id, result) do
    Ravner.Domains.upsert_domain_metadata(domain_id, %{
      risk_score: result.overall_score,
      risk_grade: result.grade,
      risk_coverage: result.coverage,
      risk_incomplete: result.incomplete?,
      risk_deductions: result.deductions,
      risk_drivers: result.drivers
    })
  end

  # Vulnerability findings come from the canonical set (live repository rows and surface
  # findings, deduplicated), so a CVE is counted once. Secrets are counted from the secrets
  # table, not from findings or cached repo counters.
  defp domain_vuln_findings(domain_id) do
    domain_id
    |> Ravner.SecurityScans.unified_findings_for_domain()
    |> vuln_findings()
  end

  defp vuln_findings(findings) do
    Enum.reject(findings, fn f ->
      (f.detail || %{})["source"] in ~w(tls_audit headers_audit port_probe repo_secrets mail_audit security_txt)
    end)
  end

  # ── Measurement rules ──────────────────────────────────────────────────────

  # SCA and secrets are measured separately: an SCA run says nothing about secrets and
  # the reverse. A secrets-only repo still counts its secrets.
  defp repos_sca_measured?(repos), do: Enum.any?(repos, &(not is_nil(&1.last_scanned_at)))

  # A repo's secrets are measured when a secrets scan completed, or when active secret
  # rows exist (rows are only written by a secrets scan). The cached secrets_count is not
  # used as evidence.
  defp secrets_measured_repo_ids([]), do: []

  defp secrets_measured_repo_ids(repos) do
    repo_ids = Enum.map(repos, & &1.id)

    with_rows =
      ProjectRepositorySecret
      |> where([s], s.project_repository_id in ^repo_ids and s.status == "active")
      |> distinct(true)
      |> select([s], s.project_repository_id)
      |> Repo.all()

    for r <- repos, not is_nil(r.secrets_scanned_at) or r.id in with_rows, do: r.id
  end

  # Headers are measured when a probe got a response (http_status > 0) or headers exist.
  # A failed probe writes http_scanned_at with status 0: that is not a clean result.
  defp headers_measured?(%DomainMetadata{} = m),
    do:
      (not is_nil(m.http_scanned_at) and (m.http_status || 0) > 0) or
        (is_map(m.security_headers) and map_size(m.security_headers) > 0)

  defp headers_measured?(_), do: false

  # Measured only when a port probe ran successfully (`ports_scanned_at`). `scanned_at`
  # belongs to the HTTP probe and says nothing about ports.
  defp ports_measured?(%DomainMetadata{} = m), do: not is_nil(m.ports_scanned_at)

  defp ports_measured?(_), do: false

  defp count_by_severity(findings) do
    %{
      critical: Enum.count(findings, &(&1.severity == "critical")),
      high: Enum.count(findings, &(&1.severity == "high")),
      medium: Enum.count(findings, &(&1.severity == "medium"))
    }
  end

  # ── Scoring input builders ─────────────────────────────────────────────────

  defp vulnerability_input(data) do
    keys = [:critical_vulns, :high_vulns, :medium_vulns]

    if Enum.all?(keys, &is_nil(Map.get(data, &1))) do
      :unmeasured
    else
      sev = fn key, severity ->
        for i <- 1..max(Map.get(data, key, 0) || 0, 0)//1,
            do: %{key: "#{severity}-#{i}", severity: severity, direct: true}
      end

      sev.(:critical_vulns, "critical") ++
        sev.(:high_vulns, "high") ++ sev.(:medium_vulns, "medium")
    end
  end

  defp ssl_input(data) do
    days = Map.get(data, :ssl_days_remaining)
    expired? = Map.get(data, :ssl_expired?, false) == true

    if is_nil(days) and not expired?, do: :unmeasured, else: %{days: days, expired?: expired?}
  end

  defp uptime_input(data) do
    up = Map.get(data, :is_up)
    ratio = Map.get(data, :uptime_ratio)

    if is_nil(up) and is_nil(ratio), do: :unmeasured, else: %{up: up, ratio: ratio}
  end

  # ── Project aggregation ────────────────────────────────────────────────────

  # No repo has a completed secrets scan: the secrets dimension is unmeasured, not zero.
  defp secrets_input(repos) do
    case secrets_measured_repo_ids(repos) do
      [] -> nil
      ids -> count_active_repo_secrets(ids)
    end
  end

  defp count_active_repo_secrets(repo_ids) when is_list(repo_ids) do
    ProjectRepositorySecret
    |> where([s], s.project_repository_id in ^repo_ids and s.status == "active")
    |> Repo.aggregate(:count)
  end

  defp list_project_domain_vuln_findings(domain_ids) do
    Enum.flat_map(domain_ids, &domain_vuln_findings/1)
  end

  defp fetch_domain_metas([]), do: []

  defp fetch_domain_metas(domain_ids) do
    DomainMetadata |> where([m], m.domain_id in ^domain_ids) |> Repo.all()
  end

  defp project_has_readings?(metas, repos, findings) do
    Enum.any?(metas, &has_readings?(&1)) or any_repo_readings?(repos) or findings != []
  end

  defp min_ssl_days(metas) do
    metas
    |> Enum.map(& &1.ssl_days_remaining)
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  defp combined_headers(metas) do
    measured = Enum.filter(metas, &headers_measured?/1)

    if measured == [],
      do: nil,
      else: Enum.reduce(measured, %{}, fn m, acc -> Map.merge(acc, m.security_headers || %{}) end)
  end

  defp combined_up(metas) do
    known = Enum.reject(metas, &is_nil(&1.is_up))

    cond do
      known == [] -> nil
      Enum.any?(known, &(&1.is_up == false)) -> false
      true -> true
    end
  end

  defp combined_ports(metas) do
    measured = Enum.filter(metas, &ports_measured?/1)

    if measured == [],
      do: nil,
      else: measured |> Enum.flat_map(&(&1.open_ports || [])) |> Enum.uniq()
  end

  # ── Helpers ────────────────────────────────────────────────────────────────

  defp meta_has_readings?(nil), do: false

  defp meta_has_readings?(%DomainMetadata{} = m) do
    Enum.any?(
      [
        m.scanned_at,
        m.http_scanned_at,
        m.last_security_scan_at,
        m.last_heartbeat_at,
        m.ssl_days_remaining,
        m.http_status,
        m.dns_scanned_at
      ],
      &(not is_nil(&1))
    ) or
      (is_map(m.security_headers) and map_size(m.security_headers) > 0) or
      (is_list(m.open_ports) and m.open_ports != [])
  end

  defp any_repo_readings?(repos) do
    Enum.any?(repos, &(not is_nil(&1.last_scanned_at) or secrets_measured_repo_ids([&1]) != []))
  end

  defp to_result(r) do
    %{
      overall_score: r.score,
      grade: r.grade,
      coverage: r.coverage,
      incomplete?: r.incomplete?,
      measured: r.measured,
      unmeasured: r.unmeasured,
      deductions: r.deductions,
      drivers: r.drivers
    }
  end

  defp normalize_input(list) when is_list(list), do: Map.new(list)
  defp normalize_input(map) when is_map(map), do: map
  defp normalize_input(_), do: %{}
end
