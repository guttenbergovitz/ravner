defmodule Ravner.Inventory.Repositories do
  @moduledoc """
  Sub-context for project and domain repository governance, primary repository
  resolution, and repository vulnerability/secret queries.

  Delegated from `Ravner.Inventory`.
  """

  import Ecto.Query

  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory.ProjectRepository
  alias Ravner.Repo

  @spec list_project_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  def list_project_repositories(project_id) do
    domain_ids_query =
      from(d in Ravner.Domains.Domain, where: d.project_id == ^project_id, select: d.id)

    ProjectRepository
    |> where([r], r.project_id == ^project_id or r.domain_id in subquery(domain_ids_query))
    |> order_by([r], asc: r.kind, asc: r.id)
    |> Repo.all()
    |> Ash.load!([:domain], AshRunner.auth_opts())
  end

  @spec list_all_repositories(keyword()) :: [ProjectRepository.t()]
  def list_all_repositories(_opts \\ []) do
    ProjectRepository
    |> order_by([r], desc: r.inserted_at, desc: r.id)
    |> Repo.all()
    |> Ash.load!([:project, :domain], AshRunner.auth_opts())
  end

  @spec repository_stats() :: %{
          total: non_neg_integer(),
          vulnerable: non_neg_integer(),
          cve_count: non_neg_integer(),
          critical_count: non_neg_integer(),
          high_count: non_neg_integer(),
          secrets_count: non_neg_integer(),
          leaking_repos_count: non_neg_integer(),
          providers: %{optional(String.t()) => non_neg_integer()}
        }
  def repository_stats do
    repos = Repo.all(ProjectRepository)

    vulnerable_repos = Enum.filter(repos, &((&1.vulnerability_count || 0) > 0))
    total_cves = Enum.sum(Enum.map(repos, &(&1.vulnerability_count || 0)))
    critical_cves = Enum.sum(Enum.map(repos, &(&1.critical_vuln_count || 0)))
    high_cves = Enum.sum(Enum.map(repos, &(&1.high_vuln_count || 0)))

    providers =
      repos
      |> Enum.map(&(&1.provider || "other"))
      |> Enum.frequencies()

    total_secrets = Enum.sum(Enum.map(repos, &(&1.secrets_count || 0)))
    leaking_repos = Enum.filter(repos, &((&1.secrets_count || 0) > 0))

    %{
      total: length(repos),
      vulnerable: length(vulnerable_repos),
      cve_count: total_cves,
      critical_count: critical_cves,
      high_count: high_cves,
      secrets_count: total_secrets,
      leaking_repos_count: length(leaking_repos),
      providers: providers
    }
  end

  @spec list_domain_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  def list_domain_repositories(domain_id) do
    ProjectRepository
    |> where([r], r.domain_id == ^domain_id)
    |> order_by([r], desc: r.is_primary, asc: r.kind, asc: r.id)
    |> Repo.all()
  end

  @spec list_all_repositories_for_domain(map()) :: [ProjectRepository.t()]
  def list_all_repositories_for_domain(%{id: domain_id} = domain) do
    query =
      if domain.project_id do
        ProjectRepository
        |> where(
          [r],
          r.domain_id == ^domain_id or
            (r.project_id == ^domain.project_id and is_nil(r.domain_id))
        )
      else
        ProjectRepository
        |> where([r], r.domain_id == ^domain_id)
      end

    query
    |> order_by([r],
      desc: r.domain_id == ^domain_id and r.is_primary,
      desc: r.domain_id == ^domain_id,
      asc: r.kind,
      asc: r.id
    )
    |> Repo.all()
    |> Enum.uniq_by(& &1.url)
  end

  def list_all_repositories_for_domain(_), do: []

  @spec get_primary_repository_for_domain(map()) :: ProjectRepository.t() | nil
  def get_primary_repository_for_domain(%{id: domain_id} = domain) do
    direct_primary =
      ProjectRepository
      |> where([r], r.domain_id == ^domain_id and r.is_primary == true)
      |> limit(1)
      |> Repo.one()

    if direct_primary do
      direct_primary
    else
      resolve_fallback_primary_repository(domain_id, domain.project_id)
    end
  end

  def get_primary_repository_for_domain(_), do: nil

  defp resolve_fallback_primary_repository(domain_id, project_id) do
    direct_any =
      ProjectRepository
      |> where([r], r.domain_id == ^domain_id)
      |> order_by([r], asc: r.id)
      |> limit(1)
      |> Repo.one()

    cond do
      direct_any -> direct_any
      project_id -> resolve_project_primary_repository(project_id)
      true -> nil
    end
  end

  defp resolve_project_primary_repository(project_id) do
    ProjectRepository
    |> where(
      [r],
      r.project_id == ^project_id and is_nil(r.domain_id) and r.is_primary == true
    )
    |> limit(1)
    |> Repo.one() ||
      ProjectRepository
      |> where([r], r.project_id == ^project_id and is_nil(r.domain_id))
      |> order_by([r], asc: r.id)
      |> limit(1)
      |> Repo.one()
  end

  @spec set_primary_repository_for_domain(integer() | String.t(), integer(), map()) ::
          {:ok, ProjectRepository.t()} | {:error, term()}
  def set_primary_repository_for_domain(repo_id, domain_id, actor) do
    ProjectRepository
    |> where([r], r.domain_id == ^domain_id and r.id != ^repo_id)
    |> Repo.update_all(set: [is_primary: false])

    target = get_project_repository!(repo_id)

    with {:ok, updated} <-
           update_project_repository(target, %{is_primary: true, domain_id: domain_id},
             actor: actor
           ),
         domain <- Ravner.Domains.get_domain!(domain_id),
         {:ok, _} <-
           Ravner.Domains.update_domain(domain, %{repository_url: updated.url}, actor: actor) do
      {:ok, updated}
    end
  end

  @spec get_project_repository!(integer() | String.t()) :: ProjectRepository.t()
  def get_project_repository!(id), do: Repo.get!(ProjectRepository, id)

  @spec scan_project_repository(ProjectRepository.t() | integer(), keyword()) ::
          {:ok, map()} | {:error, String.t()}
  def scan_project_repository(repo_or_id, opts \\ []) do
    Ravner.Scans.RepoScanner.scan_repository(repo_or_id, opts)
  end

  @spec list_repository_vulnerabilities(integer()) ::
          [Ravner.Scans.ProjectRepositoryVulnerability.t()]
  def list_repository_vulnerabilities(repo_id) do
    Ravner.SecurityScans.list_repository_vulnerabilities(repo_id)
  end

  @spec list_repository_secrets(integer(), keyword()) ::
          [Ravner.Scans.ProjectRepositorySecret.t()]
  def list_repository_secrets(repo_id, opts \\ []) do
    Ravner.Scans.SecretsScanner.list_repository_secrets(repo_id, opts)
  end

  @spec list_project_secrets(integer() | String.t(), keyword()) ::
          [Ravner.Scans.ProjectRepositorySecret.t()]
  def list_project_secrets(project_id, opts \\ []) do
    Ravner.Scans.SecretsScanner.list_project_secrets(project_id, opts)
  end

  @spec mark_secret_status(integer(), String.t()) ::
          {:ok, Ravner.Scans.ProjectRepositorySecret.t()} | {:error, term()}
  def mark_secret_status(secret_id, status) do
    Ravner.Scans.SecretsScanner.mark_secret_status(secret_id, status)
  end

  @spec create_project_repository(map(), keyword()) ::
          {:ok, ProjectRepository.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_project_repository(attrs \\ %{}, opts \\ []) do
    AshRunner.execute(
      ProjectRepository,
      :create,
      attrs,
      opts,
      ProjectRepository.changeset(%ProjectRepository{}, attrs),
      "Ravner.Inventory"
    )
  end

  @spec update_project_repository(ProjectRepository.t(), map(), keyword()) ::
          {:ok, ProjectRepository.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_project_repository(%ProjectRepository{} = repo, attrs, opts \\ []) do
    AshRunner.execute(
      repo,
      :update,
      attrs,
      opts,
      ProjectRepository.changeset(repo, attrs),
      "Ravner.Inventory"
    )
  end

  @spec delete_project_repository(ProjectRepository.t(), keyword()) ::
          {:ok, ProjectRepository.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_project_repository(%ProjectRepository{} = repo, opts \\ []) do
    AshRunner.execute(
      repo,
      :destroy,
      %{},
      opts,
      ProjectRepository.changeset(repo, %{}),
      "Ravner.Inventory"
    )
  end

  @spec change_project_repository(ProjectRepository.t()) :: Ecto.Changeset.t()
  def change_project_repository(%ProjectRepository{} = repo \\ %ProjectRepository{}) do
    ProjectRepository.changeset(repo, %{})
  end
end
