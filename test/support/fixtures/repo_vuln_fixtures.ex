defmodule Ravner.RepoVulnFixtures do
  @moduledoc """
  Inserts live repository vulnerability rows. These are the source of truth for risk,
  so tests seed findings here rather than through cached repository counters.
  """

  alias Ravner.Repo
  alias Ravner.Scans.ProjectRepositoryVulnerability

  def add_vuln!(repo_id, severity \\ "critical", overrides \\ []) do
    n = System.unique_integer([:positive])

    attrs =
      %{
        project_repository_id: repo_id,
        ecosystem: "npm",
        package_name: "pkg-#{n}",
        package_version: "1.0.0",
        cve_id: "CVE-2099-#{n}",
        osv_id: "GHSA-test-#{n}",
        severity: severity,
        summary: "fixture"
      }
      |> Map.merge(Map.new(overrides))

    %ProjectRepositoryVulnerability{}
    |> ProjectRepositoryVulnerability.changeset(attrs)
    |> Repo.insert!()
  end
end
