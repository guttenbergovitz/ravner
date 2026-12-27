defmodule Ravner.Inventory.Repositories do
  @moduledoc """
  Sub-context for project and domain repository governance, primary repository
  resolution, and repository vulnerability/secret queries.

  Delegated from `Ravner.Inventory`.
  """

  import Ecto.Query
  require Ash.Query

  alias Ravner.Governance.AshRunner

  alias Ravner.Inventory.{
    Application,
    ApplicationDomain,
    ApplicationRepository,
    ProjectRepository
  }

  alias Ravner.Repo
  alias Ravner.Scans.{ProjectRepositorySecret, ProjectRepositoryVulnerability}

  @type resolved_repository :: %{
          repository: ProjectRepository.t(),
          source: :application | :domain | :project
        }

  @spec list_project_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  def list_project_repositories(project_id) do
    domain_ids_query =
      from(d in Ravner.Domains.Domain, where: d.project_id == ^project_id, select: d.id)

    app_repo_ids_query =
      from(ar in ApplicationRepository,
        join: a in Application,
        on: a.id == ar.application_id,
        where: a.project_id == ^project_id,
        select: ar.project_repository_id
      )

    ProjectRepository
    |> where(
      [r],
      r.project_id == ^project_id or
        r.domain_id in subquery(domain_ids_query) or
        r.id in subquery(app_repo_ids_query)
    )
    |> order_by([r], asc: r.kind, asc: r.id)
    |> Repo.all()
    |> Ash.load!([:domain, :applications, :technical_owner], AshRunner.auth_opts())
  end

  @spec list_all_repositories(keyword()) :: [ProjectRepository.t()]
  def list_all_repositories(_opts \\ []) do
    ProjectRepository
    |> order_by([r], desc: r.inserted_at, desc: r.id)
    |> Repo.all()
    |> Ash.load!([:project, :domain, :applications, :technical_owner], AshRunner.auth_opts())
  end

  @spec repository_stats() :: %{
          total: non_neg_integer(),
          scanned: non_neg_integer(),
          secrets_scanned: non_neg_integer(),
          secrets_complete: non_neg_integer(),
          vulnerable: non_neg_integer(),
          cve_count: non_neg_integer(),
          critical_count: non_neg_integer(),
          high_count: non_neg_integer(),
          secrets_count: non_neg_integer(),
          leaking_repos_count: non_neg_integer(),
          providers: %{optional(String.t()) => non_neg_integer()}
        }
  # Counts come from the live rows (vulnerabilities and active secrets), never from the
  # cached per-repo counters, so they agree with the canonical findings set.
  def repository_stats do
    repos = Repo.all(ProjectRepository)

    by_severity =
      from(v in ProjectRepositoryVulnerability,
        group_by: v.severity,
        select: {v.severity, count(v.id)}
      )
      |> Repo.all()
      |> Map.new()

    vulnerable_repo_ids =
      from(v in ProjectRepositoryVulnerability,
        distinct: true,
        select: v.project_repository_id
      )
      |> Repo.all()

    leaking_repo_ids =
      from(s in ProjectRepositorySecret,
        where: s.status == "active",
        distinct: true,
        select: s.project_repository_id
      )
      |> Repo.all()

    secrets_count =
      from(s in ProjectRepositorySecret, where: s.status == "active")
      |> Repo.aggregate(:count)

    %{
      total: length(repos),
      scanned: Enum.count(repos, &(&1.last_scanned_at != nil)),
      secrets_scanned: Enum.count(repos, &(&1.secrets_scanned_at != nil)),
      secrets_complete:
        Enum.count(repos, &(&1.secrets_scanned_at != nil and &1.secrets_scan_complete == true)),
      vulnerable: length(vulnerable_repo_ids),
      cve_count: Repo.aggregate(ProjectRepositoryVulnerability, :count),
      critical_count: Map.get(by_severity, "critical", 0),
      high_count: Map.get(by_severity, "high", 0),
      secrets_count: secrets_count,
      leaking_repos_count: length(leaking_repo_ids),
      providers: repos |> Enum.map(&(&1.provider || "other")) |> Enum.frequencies()
    }
  end

  @spec list_domain_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  def list_domain_repositories(domain_id) do
    ProjectRepository
    |> where([r], r.domain_id == ^domain_id)
    |> order_by([r], desc: r.is_primary, asc: r.kind, asc: r.id)
    |> Repo.all()
    |> Ash.load!([:technical_owner], AshRunner.auth_opts())
  end

  @doc """
  Canonical resolver for all repositories backing a domain (ADR 0012).

  Precedence (deduplicated by `repo.id`):
  1. Repositories linked to `domain.application_id` via `application_repositories` (`:application`)
  2. Repositories linked directly to `domain.id` (`:domain`)
  3. Project-level fallback repositories (`r.project_id == domain.project_id`, `is_nil(r.domain_id)`,
     and not linked to any Application) (`:project`)
  """
  @spec resolve_repositories_for_domain_with_source(map() | nil) :: [resolved_repository()]
  def resolve_repositories_for_domain_with_source(%{id: domain_id} = domain) do
    app_ids = resolve_application_ids_for_domain(domain)
    app_repos = list_application_repositories_for_domain_apps(app_ids)
    domain_repos = list_direct_domain_repositories_tagged(domain_id)
    project_repos = list_project_fallback_repositories_tagged(Map.get(domain, :project_id))

    (app_repos ++ domain_repos ++ project_repos)
    |> Enum.uniq_by(& &1.repository.id)
  end

  def resolve_repositories_for_domain_with_source(_), do: []

  @doc """
  The repositories whose findings belong to the domain: linked to it directly or through
  its application. Unassigned project repositories are only pointed at (ADR 0012).
  """
  @spec resolve_assigned_repositories_for_domain(map() | nil) :: [resolved_repository()]
  def resolve_assigned_repositories_for_domain(domain) do
    domain
    |> resolve_repositories_for_domain_with_source()
    |> Enum.reject(&(&1.source == :project))
  end

  @doc """
  Repositories of the given projects that are assigned to no domain and no application.
  """
  @spec list_unassigned_project_repositories([integer()]) :: [ProjectRepository.t()]
  def list_unassigned_project_repositories(project_ids) do
    linked_app_repo_ids = from(ar in ApplicationRepository, select: ar.project_repository_id)

    ProjectRepository
    |> where(
      [r],
      r.project_id in ^project_ids and is_nil(r.domain_id) and
        r.id not in subquery(linked_app_repo_ids)
    )
    |> order_by([r], desc: r.is_primary, asc: r.kind, asc: r.id)
    |> Repo.all()
  end

  @doc """
  Canonical list of `ProjectRepository` structs backing a domain (ADR 0012).
  """
  @spec resolve_repositories_for_domain(map() | nil) :: [ProjectRepository.t()]
  def resolve_repositories_for_domain(domain) do
    domain
    |> resolve_repositories_for_domain_with_source()
    |> Enum.map(& &1.repository)
  end

  @doc """
  Domain ids whose security view can change when `repo` is scanned: the domain it is
  linked to directly, domains of its project (fallback), and domains of applications
  that use it. Over-notifying is harmless; missing a domain is not.
  """
  @spec affected_domain_ids(ProjectRepository.t()) :: [integer()]
  def affected_domain_ids(%ProjectRepository{id: repo_id} = repo) do
    app_ids =
      from(ar in ApplicationRepository,
        where: ar.project_repository_id == ^repo_id,
        select: ar.application_id
      )
      |> Repo.all()

    app_domain_ids =
      from(ad in ApplicationDomain,
        where: ad.application_id in ^app_ids,
        select: ad.domain_id
      )
      |> Repo.all()

    app_primary_ids =
      from(d in Ravner.Domains.Domain, where: d.application_id in ^app_ids, select: d.id)
      |> Repo.all()

    project_ids =
      case repo.project_id do
        nil ->
          []

        project_id ->
          from(d in Ravner.Domains.Domain, where: d.project_id == ^project_id, select: d.id)
          |> Repo.all()
      end

    ([repo.domain_id] ++ app_domain_ids ++ app_primary_ids ++ project_ids)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  @doc """
  Critical and high vulnerability counts of orphan repositories: repositories no domain
  resolves to. Portfolio and domain views cannot see them, so compliance adds them.
  """
  @spec orphan_repository_vulnerability_counts() :: %{
          critical: non_neg_integer(),
          high: non_neg_integer()
        }
  def orphan_repository_vulnerability_counts do
    orphan_ids =
      ProjectRepository
      |> Repo.all()
      |> Enum.filter(&(affected_domain_ids(&1) == []))
      |> Enum.map(& &1.id)

    counts =
      from(v in ProjectRepositoryVulnerability,
        where: v.project_repository_id in ^orphan_ids,
        group_by: v.severity,
        select: {v.severity, count(v.id)}
      )
      |> Repo.all()
      |> Map.new()

    %{critical: Map.get(counts, "critical", 0), high: Map.get(counts, "high", 0)}
  end

  @spec list_all_repositories_for_domain(map()) :: [ProjectRepository.t()]
  def list_all_repositories_for_domain(domain), do: resolve_repositories_for_domain(domain)

  @doc """
  Returns all unique domain IDs affected by a repository (direct `repo.domain_id`
  plus every domain attached to any `Application` linked to `repo` via `application_repositories`,
  traversing both M:N `application_domains` and legacy `domains.application_id`).
  """
  @spec list_affected_domain_ids_for_repository(ProjectRepository.t() | integer()) :: [integer()]
  def list_affected_domain_ids_for_repository(%ProjectRepository{
        id: repo_id,
        domain_id: direct_id,
        project_id: project_id
      }) do
    app_ids_query =
      from(ar in ApplicationRepository,
        where: ar.project_repository_id == ^repo_id,
        select: ar.application_id
      )

    m2m_domain_ids =
      ApplicationDomain
      |> where([ad], ad.application_id in subquery(app_ids_query))
      |> select([ad], ad.domain_id)
      |> Repo.all()

    legacy_domain_ids =
      Ravner.Domains.Domain
      |> where([d], d.application_id in subquery(app_ids_query))
      |> select([d], d.id)
      |> Repo.all()

    # Project fallback (ADR 0012): a repo with no domain and no application link is
    # resolved onto every domain of its project, so it affects all of them.
    fallback_domain_ids =
      if is_nil(direct_id) and not is_nil(project_id) and
           not Repo.exists?(
             from(ar in ApplicationRepository, where: ar.project_repository_id == ^repo_id)
           ) do
        Ravner.Domains.Domain
        |> where([d], d.project_id == ^project_id)
        |> select([d], d.id)
        |> Repo.all()
      else
        []
      end

    ([direct_id] ++ m2m_domain_ids ++ legacy_domain_ids ++ fallback_domain_ids)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  def list_affected_domain_ids_for_repository(repo_id) when is_integer(repo_id) do
    case Repo.get(ProjectRepository, repo_id) do
      nil -> []
      repo -> list_affected_domain_ids_for_repository(repo)
    end
  end

  @spec list_domain_applications(integer() | String.t()) :: [ApplicationDomain.t()]
  def list_domain_applications(domain_id) do
    ApplicationDomain
    |> where([ad], ad.domain_id == ^domain_id)
    |> order_by([ad], desc: ad.role == "primary", asc: ad.mount_path, asc: ad.id)
    |> Repo.all()
    |> Ash.load!(
      [application: [:documentation_links, :maintainer_organization]],
      AshRunner.auth_opts()
    )
  end

  @spec list_application_domains(integer() | String.t()) :: [ApplicationDomain.t()]
  def list_application_domains(application_id) do
    ApplicationDomain
    |> where([ad], ad.application_id == ^application_id)
    |> order_by([ad], desc: ad.role == "primary", asc: ad.mount_path, asc: ad.id)
    |> Repo.all()
    |> Ash.load!([:domain], AshRunner.auth_opts())
  end

  @spec link_application_domain(integer(), integer(), keyword()) ::
          {:ok, ApplicationDomain.t()} | {:error, term()}
  def link_application_domain(application_id, domain_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    mount_path = normalize_mount_path(Keyword.get(opts, :mount_path, "/"))
    role = Keyword.get(opts, :role, "primary")

    result =
      ApplicationDomain
      |> Ash.Changeset.for_create(
        :create,
        %{
          application_id: application_id,
          domain_id: domain_id,
          mount_path: mount_path,
          role: role
        },
        actor: actor
      )
      |> Ash.create()
      |> normalize_join_result()

    recalc_on_success(result, [domain_id])
  end

  @spec unlink_application_domain(integer(), integer(), keyword()) :: :ok | {:error, term()}
  def unlink_application_domain(application_id, domain_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    mount_path = Keyword.get(opts, :mount_path)

    query =
      if mount_path do
        Ash.Query.filter(
          ApplicationDomain,
          application_id == ^application_id and domain_id == ^domain_id and
            mount_path == ^mount_path
        )
      else
        Ash.Query.filter(
          ApplicationDomain,
          application_id == ^application_id and domain_id == ^domain_id
        )
      end

    result =
      case Ash.read(query, AshRunner.auth_opts()) do
        {:ok, []} ->
          {:error, :not_found}

        {:ok, joins} ->
          destroy_application_domain_joins(joins, actor)

        error ->
          normalize_join_result(error)
      end

    recalc_on_success(result, [domain_id])
  end

  @spec list_application_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  def list_application_repositories(app_id) do
    ProjectRepository
    |> join(:inner, [r], ar in ApplicationRepository, on: ar.project_repository_id == r.id)
    |> where([_r, ar], ar.application_id == ^app_id)
    |> order_by([r, ar], desc: ar.role == "primary", desc: r.is_primary, asc: r.kind, asc: r.id)
    |> Repo.all()
    |> Ash.load!([:technical_owner], AshRunner.auth_opts())
  end

  @spec link_application_repository(integer(), integer(), keyword()) ::
          {:ok, ApplicationRepository.t()} | {:error, term()}
  def link_application_repository(application_id, repository_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    role = Keyword.get(opts, :role, "primary")

    with_repo_recalc(repository_id, [application_id], fn ->
      ApplicationRepository
      |> Ash.Changeset.for_create(
        :create,
        %{application_id: application_id, project_repository_id: repository_id, role: role},
        actor: actor
      )
      |> Ash.create()
      |> normalize_join_result()
    end)
  end

  @spec unlink_application_repository(integer(), integer(), keyword()) ::
          :ok | {:error, term()}
  def unlink_application_repository(application_id, repository_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    with_repo_recalc(repository_id, [application_id], fn ->
      case ApplicationRepository
           |> Ash.Query.filter(
             application_id == ^application_id and project_repository_id == ^repository_id
           )
           |> Ash.read_one(AshRunner.auth_opts()) do
        {:ok, %ApplicationRepository{} = join} ->
          join
          |> Ash.destroy(actor: actor)
          |> normalize_join_result()

        _ ->
          {:error, :not_found}
      end
    end)
  end

  @spec get_primary_repository_for_domain(map()) :: ProjectRepository.t() | nil
  def get_primary_repository_for_domain(%{id: domain_id} = domain) do
    direct_primary =
      ProjectRepository
      |> where([r], r.domain_id == ^domain_id and r.is_primary == true)
      |> limit(1)
      |> Repo.one()

    direct_primary ||
      domain
      |> resolve_assigned_repositories_for_domain()
      |> List.first()
      |> then(&(&1 && &1.repository))
  end

  def get_primary_repository_for_domain(_), do: nil

  defp resolve_application_ids_for_domain(%{id: domain_id} = domain) do
    m2m_app_ids =
      ApplicationDomain
      |> where([ad], ad.domain_id == ^domain_id)
      |> order_by([ad], desc: ad.role == "primary", asc: ad.mount_path, asc: ad.id)
      |> select([ad], ad.application_id)
      |> Repo.all()

    (m2m_app_ids ++ [Map.get(domain, :application_id)])
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp list_application_repositories_for_domain_apps([]), do: []

  defp list_application_repositories_for_domain_apps(app_ids) do
    ProjectRepository
    |> join(:inner, [r], ar in ApplicationRepository, on: ar.project_repository_id == r.id)
    |> where([_r, ar], ar.application_id in ^app_ids)
    |> order_by([r, ar], desc: ar.role == "primary", desc: r.is_primary, asc: r.kind, asc: r.id)
    |> Repo.all()
    |> Enum.map(&%{repository: &1, source: :application})
  end

  defp destroy_application_domain_joins(joins, actor) do
    Enum.reduce_while(joins, :ok, fn join, :ok ->
      case join |> Ash.destroy(actor: actor) |> normalize_join_result() do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp normalize_mount_path(path) when is_binary(path) do
    case String.trim(path) do
      "" -> "/"
      trimmed -> trimmed
    end
  end

  defp normalize_mount_path(_), do: "/"

  defp list_direct_domain_repositories_tagged(domain_id) do
    domain_id
    |> list_domain_repositories()
    |> Enum.map(&%{repository: &1, source: :domain})
  end

  defp list_project_fallback_repositories_tagged(nil), do: []

  defp list_project_fallback_repositories_tagged(project_id) do
    [project_id]
    |> list_unassigned_project_repositories()
    |> Enum.map(&%{repository: &1, source: :project})
  end

  defp normalize_join_result({:error, %Ash.Error.Forbidden{}}), do: {:error, :forbidden}
  defp normalize_join_result(other), do: other

  @spec set_primary_repository_for_domain(integer() | String.t(), integer(), map()) ::
          {:ok, ProjectRepository.t()} | {:error, term()}
  def set_primary_repository_for_domain(repo_id, domain_id, actor) do
    ProjectRepository
    |> where([r], r.domain_id == ^domain_id and r.id != ^repo_id)
    |> Repo.update_all(set: [is_primary: false])

    target = get_project_repository!(repo_id)

    update_project_repository(target, %{is_primary: true, domain_id: domain_id}, actor: actor)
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
    with_repo_recalc(repo.id, [], fn ->
      AshRunner.execute(
        repo,
        :update,
        attrs,
        opts,
        ProjectRepository.changeset(repo, attrs),
        "Ravner.Inventory"
      )
    end)
  end

  @spec delete_project_repository(ProjectRepository.t(), keyword()) ::
          {:ok, ProjectRepository.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_project_repository(%ProjectRepository{} = repo, opts \\ []) do
    with_repo_recalc(repo.id, [], fn ->
      AshRunner.execute(
        repo,
        :destroy,
        %{},
        opts,
        ProjectRepository.changeset(repo, %{}),
        "Ravner.Inventory"
      )
    end)
  end

  # Risk is derived from the repositories that resolve to a domain. Any change to that set
  # (link, unlink, update, delete) recalculates every domain that resolved the repo before
  # or after the change, so the grade never trails the data.
  defp with_repo_recalc(repo_id, app_ids, fun) do
    before = repo_affected_domains(repo_id) ++ app_domains(app_ids)
    result = fun.()

    if ok?(result) do
      (before ++ repo_affected_domains(repo_id) ++ app_domains(app_ids))
      |> Enum.uniq()
      |> Enum.each(&Ravner.Governance.RiskScore.recalculate_for_domain/1)
    end

    result
  end

  defp recalc_on_success(result, domain_ids) do
    if ok?(result),
      do: Enum.each(Enum.uniq(domain_ids), &Ravner.Governance.RiskScore.recalculate_for_domain/1)

    result
  end

  defp repo_affected_domains(nil), do: []
  defp repo_affected_domains(repo_id), do: list_affected_domain_ids_for_repository(repo_id)

  defp app_domains([]), do: []

  defp app_domains(app_ids) do
    ApplicationDomain
    |> where([ad], ad.application_id in ^app_ids)
    |> select([ad], ad.domain_id)
    |> Repo.all()
  end

  defp ok?({:ok, _}), do: true
  defp ok?(:ok), do: true
  defp ok?(_), do: false

  @spec change_project_repository(ProjectRepository.t()) :: Ecto.Changeset.t()
  def change_project_repository(%ProjectRepository{} = repo \\ %ProjectRepository{}) do
    ProjectRepository.changeset(repo, %{})
  end
end
