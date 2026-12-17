defmodule Ravner.Governance.RepositoryEvidence do
  @moduledoc """
  Evidence summary of repository SCA scans, for compliance controls.

  Reads the latest scan per tracked repository and the open vulnerabilities
  recorded from it. It returns counts only, so controls can say what was checked
  and what was not, without loading findings.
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
          kev_unknown_open: non_neg_integer()
        }

  @spec summary() :: t()
  def summary do
    total = Repo.aggregate(ProjectRepository, :count, :id)

    latest =
      from(s in ProjectRepositoryScan,
        distinct: s.project_repository_id,
        order_by: [s.project_repository_id, desc: s.scanned_at],
        select: s.completeness
      )
      |> Repo.all()

    completeness = Enum.frequencies(latest)

    %{
      total: total,
      complete: Map.get(completeness, "complete", 0),
      partial: Map.get(completeness, "partial", 0),
      unverified: Map.get(completeness, "unverified", 0) + Map.get(completeness, "invalid", 0),
      never_scanned: max(total - length(latest), 0),
      kev_listed_open: open_kev_count("listed"),
      kev_unknown_open: open_kev_count("unknown")
    }
  end

  defp open_kev_count(status) do
    ProjectRepositoryVulnerability
    |> where([v], v.kev_status == ^status and v.accepted_risk == false)
    |> Repo.aggregate(:count, :id)
  end
end
