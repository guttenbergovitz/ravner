defmodule Ravner.SecurityScans.Report do
  @moduledoc """
  What the REST API and MCP say about a domain's security: findings, severity counts,
  stored risk score and how complete the last scan was.
  """

  alias Ravner.Domains.{Domain, DomainMetadata}
  alias Ravner.Repo
  alias Ravner.SecurityScans

  # Only these detail keys leave the application. Probe evidence, header values and
  # masked secret values stay in the UI.
  @detail_keys ~w(source category path cve osv_id tech version ecosystem fixed_version
                  manifest_file file_path line_number rule_name repo_source repository_url)

  @doc "Reads the domain as `actor`, so data scoping applies before anything is collected."
  @spec for_domain(integer(), struct()) :: {:ok, map()} | {:error, term()}
  def for_domain(domain_id, actor) do
    with {:ok, domain} <- Ash.get(Domain, domain_id, actor: actor) do
      findings =
        domain
        |> SecurityScans.unified_findings_for_domain()
        |> Ravner.SecurityScans.FindingHistory.annotate(domain.id)

      meta = Repo.get_by(DomainMetadata, domain_id: domain.id) || %DomainMetadata{}
      empty = %{"critical" => 0, "high" => 0, "medium" => 0, "low" => 0, "info" => 0}

      {:ok,
       %{
         domain_id: domain.id,
         domain: domain.name,
         risk: %{
           score: meta.risk_score,
           grade: meta.risk_grade,
           coverage: meta.risk_coverage,
           incomplete: meta.risk_incomplete,
           drivers: meta.risk_drivers
         },
         last_scan: SecurityScans.scan_coverage_summary(domain.id),
         severity_counts: Map.merge(empty, Enum.frequencies_by(findings, & &1.severity)),
         findings: Enum.map(findings, &finding/1),
         unassigned_project_repositories: unassigned(domain)
       }}
    end
  end

  defp finding(finding) do
    %{
      severity: finding.severity,
      title: finding.title,
      target: finding.target,
      detail: Map.take(finding.detail || %{}, @detail_keys),
      first_seen_at: get_in(finding.detail || %{}, ["history", :first_seen_at]),
      returned_at: get_in(finding.detail || %{}, ["history", :returned_at])
    }
  end

  defp unassigned(domain) do
    for %{repository: repo} = summary <- SecurityScans.unassigned_repository_summary(domain) do
      %{
        repository_url: repo.url,
        scanned: summary.scanned?,
        vulnerabilities: summary.vulnerabilities,
        secrets: summary.secrets
      }
    end
  end
end
