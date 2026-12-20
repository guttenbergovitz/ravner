defmodule Ravner.Governance.RepositoryEvidence do
  @moduledoc """
  Evidence summary of repository SCA scans, for compliance controls.

  Reads the latest scan per tracked repository, its open KEV counts, and its licence
  and IaC checks. It returns counts only, so controls can say what was checked and
  what was not, without loading findings. A repository with no scan, or a scan from
  before a check existed, counts as not checked.
  """

  import Ecto.Query

  alias Ravner.Inventory.ProjectRepository
  alias Ravner.Repo
  alias Ravner.Scans.{ProjectRepositoryScan, ProjectRepositoryVulnerability}

  @type t :: %{
          total: non_neg_integer(),
          complete: non_neg_integer(),
          partial: non_neg_integer(),
          unverified: non_neg_integer(),
          never_scanned: non_neg_integer(),
          kev_listed_open: non_neg_integer(),
          kev_unknown_open: non_neg_integer(),
          kev_overdue: non_neg_integer(),
          licence_checked: non_neg_integer(),
          licence_copyleft: non_neg_integer(),
          iac_checked: non_neg_integer(),
          iac_high: non_neg_integer(),
          iac_medium: non_neg_integer()
        }

  @spec summary() :: t()
  def summary do
    total = Repo.aggregate(ProjectRepository, :count, :id)

    latest =
      from(s in ProjectRepositoryScan,
        distinct: s.project_repository_id,
        order_by: [s.project_repository_id, desc: s.scanned_at],
        select: {s.completeness, s.supply_checks}
      )
      |> Repo.all()

    completeness = latest |> Enum.map(&elem(&1, 0)) |> Enum.frequencies()
    supply = Enum.map(latest, &(elem(&1, 1) || %{}))

    %{
      total: total,
      complete: Map.get(completeness, "complete", 0),
      partial: Map.get(completeness, "partial", 0),
      unverified: Map.get(completeness, "unverified", 0) + Map.get(completeness, "invalid", 0),
      never_scanned: max(total - length(latest), 0),
      kev_listed_open: open_kev_count("listed"),
      kev_unknown_open: open_kev_count("unknown"),
      kev_overdue: open_kev_overdue_count(),
      licence_checked: Enum.count(supply, &(get_in(&1, ["license", "coverage"]) == "complete")),
      licence_copyleft: Enum.sum(Enum.map(supply, &category_count(&1, "license", "copyleft"))),
      iac_checked: Enum.count(supply, &(get_in(&1, ["iac", "coverage"]) == "complete")),
      iac_high: Enum.sum(Enum.map(supply, &issue_count(&1, "high"))),
      iac_medium: Enum.sum(Enum.map(supply, &issue_count(&1, "medium")))
    }
  end

  defp open_kev_count(status) do
    ProjectRepositoryVulnerability
    |> where([v], v.kev_status == ^status)
    |> Repo.aggregate(:count, :id)
  end

  # Listed in KEV and past CISA's remediation deadline. Accepted risk still counts: acceptance
  # is a label, not a reduction of exposure.
  defp open_kev_overdue_count do
    today = Date.utc_today()

    ProjectRepositoryVulnerability
    |> where([v], v.kev_status == "listed")
    |> where([v], not is_nil(v.kev_due_date) and v.kev_due_date < ^today)
    |> Repo.aggregate(:count, :id)
  end

  defp category_count(supply, check, category) do
    supply
    |> get_in([check, "findings"])
    |> List.wrap()
    |> Enum.count(&(&1["category"] == category))
  end

  defp issue_count(supply, severity) do
    supply
    |> get_in(["iac", "issues"])
    |> List.wrap()
    |> Enum.count(&(&1["severity"] == severity))
  end
end
