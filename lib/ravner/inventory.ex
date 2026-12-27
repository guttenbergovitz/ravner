defmodule Ravner.Inventory do
  @moduledoc """
  Enterprise infrastructure governance context.

  Manages the corporate asset ownership hierarchy:
  `Brand` -> `Organization` -> `Project` -> `Person` -> `ProjectRole`.

  ## Architecture & Facade Pattern

  This module serves as a stable facade for enterprise governance:
  - **Mutations (`create_*`, `update_*`, `delete_*`)**:
    Delegated directly to Ash Framework resources (`Ravner.Inventory.*`).
    Each mutation evaluates declarative authorization policies (`Ash.Policy.Authorizer`)
    using the provided `:actor` option (e.g. `opts[:actor]`).
  - **Queries (`list_*`, `get_*!`)**:
    Optimized queries and Ash loaders returning strongly-typed governance structs
    for Phoenix LiveView administrative dashboards.
  """

  require Logger
  require Ash.Query

  import Ecto.Query, warn: false
  alias Ravner.Governance.AshRunner
  alias Ravner.Repo

  alias Ravner.Inventory.{
    Application,
    ApplicationCapability,
    ApplicationExternalService,
    ApplicationValueStream,
    Architecture,
    ArchitectureConstraint,
    Brand,
    BulkClassification,
    BusinessCapability,
    Datastore,
    ExternalService,
    HostingEnvironment,
    InfrastructureNode,
    NetworkAccess,
    Organization,
    Person,
    Project,
    ProjectRepository,
    ProjectRole,
    Registrar,
    Repositories,
    ValueStream
  }

  # ── Brands ───────────────────────────────────────────────────────────────────

  @doc """
  Lists all brands registered in the enterprise inventory.
  Optional `:scope` filters brands to the authorized ones if non-global.
  """
  @spec list_brands(keyword()) :: [Brand.t()]
  def list_brands(opts \\ []) do
    scope = Keyword.get(opts, :scope)

    Brand
    |> Ash.Query.sort(name: :asc)
    |> then(fn q ->
      if scope && not scope.global? do
        Ash.Query.filter(q, id in ^scope.brand_ids)
      else
        q
      end
    end)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!([:brand_manager], AshRunner.auth_opts())
  end

  @doc """
  Gets a single brand by ID. Raises Ecto.NoResultsError if not found.
  """
  @spec get_brand!(integer() | String.t()) :: Brand.t()
  def get_brand!(id) do
    Brand
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([:brand_manager], AshRunner.auth_opts())
  end

  @doc """
  Creates a new Brand resource through Ash governance actions.
  """
  @spec create_brand(map(), keyword()) :: {:ok, Brand.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_brand(attrs \\ %{}, opts \\ []) do
    execute_ash_action(Brand, :create, attrs, opts, Brand.changeset(%Brand{}, attrs))
  end

  @doc """
  Updates an existing Brand resource through Ash governance actions.
  """
  @spec update_brand(Brand.t(), map(), keyword()) ::
          {:ok, Brand.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_brand(%Brand{} = brand, attrs, opts \\ []) do
    execute_ash_action(brand, :update, attrs, opts, Brand.changeset(brand, attrs))
  end

  @doc """
  Assigns a Brand Manager to an existing Brand resource through Ash governance action.
  """
  @spec assign_brand_manager(Brand.t(), integer() | nil, keyword()) ::
          {:ok, Brand.t()} | {:error, Ecto.Changeset.t() | atom()}
  def assign_brand_manager(%Brand{} = brand, manager_id, opts \\ []) do
    execute_ash_action(
      brand,
      :assign_brand_manager,
      %{brand_manager_id: manager_id},
      opts,
      Brand.changeset(brand, %{brand_manager_id: manager_id})
    )
  end

  @doc """
  Destroys a Brand resource through Ash governance actions.
  """
  @spec delete_brand(Brand.t(), keyword()) ::
          {:ok, Brand.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_brand(%Brand{} = brand, opts \\ []) do
    execute_ash_action(brand, :destroy, %{}, opts, Brand.changeset(brand, %{}))
  end

  @doc """
  Returns a changeset for tracking Brand changes in UI forms.
  """
  @spec change_brand(Brand.t()) :: Ecto.Changeset.t()
  def change_brand(%Brand{} = brand \\ %Brand{}) do
    Brand.changeset(brand, %{})
  end

  @spec suggest_brands(String.t(), pos_integer()) :: [%{id: integer(), name: String.t()}]
  def suggest_brands(query, limit \\ 10) when is_binary(query) and byte_size(query) > 0 do
    pattern = "%#{query}%"

    Brand
    |> where([b], ilike(b.name, ^pattern))
    |> order_by([b], asc: b.name)
    |> limit(^limit)
    |> select([b], %{id: b.id, name: b.name})
    |> Repo.all()
  end

  @inventory_action_atoms [:create, :update, :destroy, :assign_brand_manager, :assign_manager]

  @doc """
  Lists all audit trail / paper trail versions for a brand, ordered from newest to oldest.
  """
  @spec list_brand_versions(Brand.t() | integer() | String.t()) :: [map()]
  def list_brand_versions(%Brand{id: id}), do: list_brand_versions(id)
  def list_brand_versions(id) when is_binary(id), do: list_brand_versions(String.to_integer(id))

  def list_brand_versions(id) when is_integer(id) do
    _ = @inventory_action_atoms

    AshRunner.list_versions(Brand.Version, id, load: [:actor])
  end

  # ── Organizations ────────────────────────────────────────────────────────────

  @spec list_organizations(keyword()) :: [Organization.t()]
  def list_organizations(opts \\ []) do
    scope = Keyword.get(opts, :scope)

    Organization
    |> Ash.Query.sort(name: :asc)
    |> then(fn q ->
      if scope && not scope.global? do
        Ash.Query.filter(q, id in ^scope.organization_ids)
      else
        q
      end
    end)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!([:brand, :manager], AshRunner.auth_opts())
  end

  @spec get_organization!(integer() | String.t()) :: Organization.t()
  def get_organization!(id),
    do:
      Organization
      |> Ash.get!(id, AshRunner.auth_opts())
      |> Ash.load!([:manager, brand: [:brand_manager]], AshRunner.auth_opts())

  @doc """
  Assigns an Organization Manager to an existing Organization resource through Ash governance action.
  """
  @spec assign_organization_manager(Organization.t(), integer() | nil, keyword()) ::
          {:ok, Organization.t()} | {:error, Ecto.Changeset.t() | atom()}
  def assign_organization_manager(%Organization{} = org, manager_id, opts \\ []) do
    execute_ash_action(
      org,
      :assign_manager,
      %{manager_id: manager_id},
      opts,
      Organization.changeset(org, %{manager_id: manager_id})
    )
  end

  @spec create_organization(map(), keyword()) ::
          {:ok, Organization.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_organization(attrs \\ %{}, opts \\ []) do
    execute_ash_action(
      Organization,
      :create,
      attrs,
      opts,
      Organization.changeset(%Organization{}, attrs)
    )
  end

  @spec update_organization(Organization.t(), map(), keyword()) ::
          {:ok, Organization.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_organization(%Organization{} = org, attrs, opts \\ []) do
    execute_ash_action(org, :update, attrs, opts, Organization.changeset(org, attrs))
  end

  @spec delete_organization(Organization.t(), keyword()) ::
          {:ok, Organization.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_organization(%Organization{} = org, opts \\ []) do
    execute_ash_action(org, :destroy, %{}, opts, Organization.changeset(org, %{}))
  end

  @spec change_organization(Organization.t()) :: Ecto.Changeset.t()
  def change_organization(%Organization{} = org \\ %Organization{}) do
    Organization.changeset(org, %{})
  end

  @doc """
  Lists all audit trail / paper trail versions for an organization, ordered from newest to oldest.
  """
  @spec list_organization_versions(Organization.t() | integer() | String.t()) :: [map()]
  def list_organization_versions(%Organization{id: id}), do: list_organization_versions(id)

  def list_organization_versions(id) when is_binary(id),
    do: list_organization_versions(String.to_integer(id))

  def list_organization_versions(id) when is_integer(id) do
    _ = @inventory_action_atoms

    AshRunner.list_versions(Organization.Version, id, load: [:actor])
  end

  # ── People ───────────────────────────────────────────────────────────────────

  @spec list_people(keyword()) :: [Person.t()]
  def list_people(opts \\ []) do
    org_id = Keyword.get(opts, :organization_id)
    scope = Keyword.get(opts, :scope)

    Person
    |> then(fn q ->
      if org_id, do: where(q, [p], p.organization_id == ^org_id), else: q
    end)
    |> then(fn q ->
      if scope && not scope.global? do
        where(
          q,
          [p],
          p.organization_id in ^scope.organization_ids or
            fragment(
              "? IN (SELECT pr.person_id FROM project_roles pr WHERE pr.project_id = ANY(?))",
              p.id,
              ^scope.project_ids
            ) or
            fragment(
              "? IN (SELECT prj.project_manager_id FROM projects prj WHERE prj.id = ANY(?))",
              p.id,
              ^scope.project_ids
            ) or
            fragment(
              "? IN (SELECT prj.product_owner_id FROM projects prj WHERE prj.id = ANY(?))",
              p.id,
              ^scope.project_ids
            )
        )
      else
        q
      end
    end)
    |> order_by([p], asc: p.last_name, asc: p.first_name)
    |> Repo.all()
    |> then(fn people ->
      actor = Keyword.get(opts, :actor)

      if actor do
        try do
          Ash.load!(people, [:organization, :user], actor: actor)
        rescue
          _e in [Ash.Error.Invalid, Ash.Error.Forbidden, Ash.Error.Unknown] ->
            Ash.load!(people, [:organization], AshRunner.auth_opts())
        end
      else
        Ash.load!(people, [:organization], AshRunner.auth_opts())
      end
    end)
  end

  @spec get_person!(integer() | String.t()) :: Person.t()
  def get_person!(id),
    do:
      Person
      |> Ash.get!(id, AshRunner.auth_opts())
      |> Ash.load!([:project_roles, organization: [:brand]], AshRunner.auth_opts())

  @spec create_person(map(), keyword()) ::
          {:ok, Person.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_person(attrs \\ %{}, opts \\ []) do
    execute_ash_action(Person, :create, attrs, opts, Person.changeset(%Person{}, attrs))
  end

  @spec update_person(Person.t(), map(), keyword()) ::
          {:ok, Person.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_person(%Person{} = person, attrs, opts \\ []) do
    execute_ash_action(person, :update, attrs, opts, Person.changeset(person, attrs))
  end

  @spec delete_person(Person.t(), keyword()) ::
          {:ok, Person.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_person(%Person{} = person, opts \\ []) do
    execute_ash_action(person, :destroy, %{}, opts, Person.changeset(person, %{}))
  end

  @spec change_person(Person.t()) :: Ecto.Changeset.t()
  def change_person(%Person{} = person \\ %Person{}) do
    Person.changeset(person, %{})
  end

  @spec suggest_people(String.t(), pos_integer()) :: [%{id: integer(), name: String.t()}]
  def suggest_people(query, limit \\ 10) when is_binary(query) and byte_size(query) > 0 do
    pattern = "%#{query}%"

    Person
    |> where([p], ilike(p.last_name, ^pattern) or ilike(p.first_name, ^pattern))
    |> order_by([p], asc: p.last_name, asc: p.first_name)
    |> limit(^limit)
    |> select([p], %{id: p.id, name: fragment("? || ' ' || ?", p.first_name, p.last_name)})
    |> Repo.all()
  end

  @doc """
  Lists all audit trail / paper trail versions for a person, ordered from newest to oldest.
  """
  @spec list_person_versions(Person.t() | integer() | String.t()) :: [map()]
  def list_person_versions(%Person{id: id}), do: list_person_versions(id)

  def list_person_versions(id) when is_binary(id),
    do: list_person_versions(String.to_integer(id))

  def list_person_versions(id) when is_integer(id) do
    _ = @inventory_action_atoms

    AshRunner.list_versions(Person.Version, id, load: [:actor])
  end

  # ── Projects ─────────────────────────────────────────────────────────────────

  @spec list_projects(keyword()) :: [Project.t()]
  def list_projects(opts \\ []) do
    org_id = Keyword.get(opts, :organization_id)
    scope = Keyword.get(opts, :scope)

    Project
    |> then(fn q ->
      if org_id, do: where(q, [p], p.organization_id == ^org_id), else: q
    end)
    |> then(fn q ->
      if scope && not scope.global? do
        where(q, [p], p.id in ^scope.project_ids)
      else
        q
      end
    end)
    |> order_by([p], asc: p.name)
    |> Repo.all()
    |> Ash.load!([:organization, :project_manager, :product_owner], AshRunner.auth_opts())
  end

  @spec get_project(integer() | String.t(), keyword()) ::
          {:ok, Project.t()} | {:error, term()}
  def get_project(id, opts \\ []) do
    auth_opts = AshRunner.auth_opts(opts)

    with {:ok, project} <- Ash.get(Project, id, auth_opts) do
      Ash.load(
        project,
        [
          :project_roles,
          :project_manager,
          :product_owner,
          organization: [:brand],
          applications: [
            :hosting_environment,
            :network_access,
            :datastores,
            :domains,
            :repositories,
            :value_streams,
            :capabilities,
            :external_services,
            :constraints
          ]
        ],
        auth_opts
      )
    end
  end

  @doc "True when a record of `resource` with `id` exists. Never raises."
  def record_exists?(resource, id) do
    match?({:ok, _}, Ash.get(resource, id, AshRunner.auth_opts()))
  end

  @spec get_project!(integer() | String.t(), keyword()) :: Project.t()
  def get_project!(id, opts \\ []) do
    case get_project(id, opts) do
      {:ok, project} -> project
      {:error, error} -> raise error
    end
  end

  @spec create_project(map(), keyword()) ::
          {:ok, Project.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_project(attrs \\ %{}, opts \\ []) do
    execute_ash_action(Project, :create, attrs, opts, Project.changeset(%Project{}, attrs))
  end

  @spec update_project(Project.t(), map(), keyword()) ::
          {:ok, Project.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_project(%Project{} = project, attrs, opts \\ []) do
    execute_ash_action(project, :update, attrs, opts, Project.changeset(project, attrs))
  end

  @spec delete_project(Project.t(), keyword()) ::
          {:ok, Project.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_project(%Project{} = project, opts \\ []) do
    execute_ash_action(project, :destroy, %{}, opts, Project.changeset(project, %{}))
  end

  @spec change_project(Project.t()) :: Ecto.Changeset.t()
  def change_project(%Project{} = project \\ %Project{}) do
    Project.changeset(project, %{})
  end

  @spec suggest_projects(String.t(), pos_integer()) :: [%{id: integer(), name: String.t()}]
  def suggest_projects(query, limit \\ 10) when is_binary(query) and byte_size(query) > 0 do
    pattern = "%#{query}%"

    Project
    |> where([p], ilike(p.name, ^pattern))
    |> order_by([p], asc: p.name)
    |> limit(^limit)
    |> select([p], %{id: p.id, name: p.name})
    |> Repo.all()
  end

  @doc """
  Lists all audit trail / paper trail versions for a project, ordered from newest to oldest.
  """
  @spec list_project_versions(Project.t() | integer() | String.t()) :: [map()]
  def list_project_versions(%Project{id: id}), do: list_project_versions(id)

  def list_project_versions(id) when is_binary(id),
    do: list_project_versions(String.to_integer(id))

  def list_project_versions(id) when is_integer(id) do
    _ = @inventory_action_atoms

    AshRunner.list_versions(Project.Version, id, load: [:actor])
  end

  # ── Project Roles ────────────────────────────────────────────────────────────

  @spec list_project_roles(integer() | String.t()) :: [ProjectRole.t()]
  def list_project_roles(project_id) do
    ProjectRole
    |> where([pr], pr.project_id == ^project_id)
    |> Repo.all()
    |> Ash.load!([:person], AshRunner.auth_opts())
  end

  @spec list_project_roles_for_person(integer() | String.t()) :: [ProjectRole.t()]
  def list_project_roles_for_person(person_id) do
    ProjectRole
    |> where([pr], pr.person_id == ^person_id)
    |> Repo.all()
    |> Ash.load!([:project], AshRunner.auth_opts())
  end

  @spec get_project_role!(integer() | String.t()) :: ProjectRole.t()
  def get_project_role!(id),
    do:
      ProjectRole
      |> Ash.get!(id, AshRunner.auth_opts())
      |> Ash.load!([:project, :person], AshRunner.auth_opts())

  @spec create_project_role(map(), keyword()) ::
          {:ok, ProjectRole.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_project_role(attrs \\ %{}, opts \\ []) do
    result =
      execute_ash_action(
        ProjectRole,
        :create,
        attrs,
        opts,
        ProjectRole.changeset(%ProjectRole{}, attrs)
      )

    case result do
      {:ok, pr} ->
        load_opts = AshRunner.auth_opts(opts)
        {:ok, Ash.load!(pr, [:project, :person], load_opts)}

      error ->
        error
    end
  end

  @spec delete_project_role(ProjectRole.t(), keyword()) ::
          {:ok, ProjectRole.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_project_role(%ProjectRole{} = pr, opts \\ []) do
    execute_ash_action(pr, :destroy, %{}, opts, ProjectRole.changeset(pr, %{}))
  end

  @spec change_project_role(ProjectRole.t()) :: Ecto.Changeset.t()
  def change_project_role(%ProjectRole{} = pr \\ %ProjectRole{}) do
    ProjectRole.changeset(pr, %{})
  end

  @doc """
  Lists all audit trail / paper trail versions for a project role, ordered from newest to oldest.
  """
  @spec list_project_role_versions(ProjectRole.t() | integer() | String.t()) :: [map()]
  def list_project_role_versions(%ProjectRole{id: id}), do: list_project_role_versions(id)

  def list_project_role_versions(id) when is_binary(id),
    do: list_project_role_versions(String.to_integer(id))

  def list_project_role_versions(id) when is_integer(id) do
    _ = @inventory_action_atoms

    AshRunner.list_versions(ProjectRole.Version, id, load: [:actor])
  end

  # ── Project Repositories (delegated to Ravner.Inventory.Repositories) ────────

  @spec list_project_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  defdelegate list_project_repositories(project_id), to: Repositories

  @doc "Lists all repositories across the inventory, preloaded with project and domain."
  @spec list_all_repositories(keyword()) :: [ProjectRepository.t()]
  defdelegate list_all_repositories(opts \\ []), to: Repositories

  @doc "Returns summary statistics for repositories across the inventory."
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
  defdelegate repository_stats(), to: Repositories

  @doc "Lists repositories attached directly to a domain."
  @spec list_domain_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  defdelegate list_domain_repositories(domain_id), to: Repositories

  @doc "Lists all repositories accessible or linked to a domain."
  @spec list_all_repositories_for_domain(map()) :: [ProjectRepository.t()]
  defdelegate list_all_repositories_for_domain(domain), to: Repositories

  @spec resolve_repositories_for_domain(map() | nil) :: [ProjectRepository.t()]
  defdelegate resolve_repositories_for_domain(domain), to: Repositories

  @doc "Domain ids whose security view changes when this repository is scanned."
  @spec affected_domain_ids(ProjectRepository.t()) :: [integer()]
  defdelegate affected_domain_ids(repository), to: Repositories

  @doc "Critical and high vulnerability counts of repositories no domain resolves to."
  @spec orphan_repository_vulnerability_counts() :: %{
          critical: non_neg_integer(),
          high: non_neg_integer()
        }
  defdelegate orphan_repository_vulnerability_counts(), to: Repositories

  @spec resolve_repositories_for_domain_with_source(map() | nil) :: [
          Repositories.resolved_repository()
        ]
  defdelegate resolve_repositories_for_domain_with_source(domain), to: Repositories

  @spec resolve_assigned_repositories_for_domain(map() | nil) ::
          [Repositories.resolved_repository()]
  defdelegate resolve_assigned_repositories_for_domain(domain), to: Repositories

  @spec list_unassigned_project_repositories([integer()]) ::
          [Ravner.Inventory.ProjectRepository.t()]
  defdelegate list_unassigned_project_repositories(project_ids), to: Repositories

  @spec list_application_repositories(integer() | String.t()) :: [ProjectRepository.t()]
  defdelegate list_application_repositories(app_id), to: Repositories

  @spec list_affected_domain_ids_for_repository(ProjectRepository.t() | integer()) :: [integer()]
  defdelegate list_affected_domain_ids_for_repository(repo_or_id), to: Repositories

  @spec link_application_repository(integer(), integer(), keyword()) ::
          {:ok, Ravner.Inventory.ApplicationRepository.t()} | {:error, term()}
  defdelegate link_application_repository(application_id, repository_id, opts \\ []),
    to: Repositories

  @spec unlink_application_repository(integer(), integer(), keyword()) :: :ok | {:error, term()}
  defdelegate unlink_application_repository(application_id, repository_id, opts \\ []),
    to: Repositories

  @spec list_domain_applications(integer() | String.t()) :: [
          Ravner.Inventory.ApplicationDomain.t()
        ]
  defdelegate list_domain_applications(domain_id), to: Repositories

  @spec list_application_domains(integer() | String.t()) :: [
          Ravner.Inventory.ApplicationDomain.t()
        ]
  defdelegate list_application_domains(application_id), to: Repositories

  @spec link_application_domain(integer(), integer(), keyword()) ::
          {:ok, Ravner.Inventory.ApplicationDomain.t()} | {:error, term()}
  defdelegate link_application_domain(application_id, domain_id, opts \\ []), to: Repositories

  @spec unlink_application_domain(integer(), integer(), keyword()) :: :ok | {:error, term()}
  defdelegate unlink_application_domain(application_id, domain_id, opts \\ []), to: Repositories

  @doc "Resolves the primary repository for a domain."
  @spec get_primary_repository_for_domain(map()) :: ProjectRepository.t() | nil
  defdelegate get_primary_repository_for_domain(domain), to: Repositories

  @doc "Designates a repository as primary for a domain, updating other direct repositories to secondary."
  @spec set_primary_repository_for_domain(integer() | String.t(), integer(), map()) ::
          {:ok, ProjectRepository.t()} | {:error, term()}
  defdelegate set_primary_repository_for_domain(repo_id, domain_id, actor), to: Repositories

  @spec get_project_repository!(integer() | String.t()) :: ProjectRepository.t()
  defdelegate get_project_repository!(id), to: Repositories

  @doc "Runs dependency vulnerability scanning on a project repository."
  @spec scan_project_repository(ProjectRepository.t() | integer(), keyword()) ::
          {:ok, map()} | {:error, String.t()}
  defdelegate scan_project_repository(repo_or_id, opts \\ []), to: Repositories

  @doc "Lists vulnerabilities discovered in a repository."
  @spec list_repository_vulnerabilities(integer()) ::
          [Ravner.Scans.ProjectRepositoryVulnerability.t()]
  defdelegate list_repository_vulnerabilities(repo_id), to: Repositories

  @doc "Lists secrets discovered in a repository."
  @spec list_repository_secrets(integer(), keyword()) ::
          [Ravner.Scans.ProjectRepositorySecret.t()]
  defdelegate list_repository_secrets(repo_id, opts \\ []), to: Repositories

  @doc "Lists secrets discovered across all repositories in a project."
  @spec list_project_secrets(integer() | String.t(), keyword()) ::
          [Ravner.Scans.ProjectRepositorySecret.t()]
  defdelegate list_project_secrets(project_id, opts \\ []), to: Repositories

  @doc "Updates the lifecycle status of a discovered secret."
  @spec mark_secret_status(integer(), String.t()) ::
          {:ok, Ravner.Scans.ProjectRepositorySecret.t()} | {:error, term()}
  defdelegate mark_secret_status(secret_id, status), to: Repositories

  @spec create_project_repository(map(), keyword()) ::
          {:ok, ProjectRepository.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_project_repository(attrs \\ %{}, opts \\ []), to: Repositories

  @spec update_project_repository(ProjectRepository.t(), map(), keyword()) ::
          {:ok, ProjectRepository.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_project_repository(repo, attrs, opts \\ []), to: Repositories

  @spec delete_project_repository(ProjectRepository.t(), keyword()) ::
          {:ok, ProjectRepository.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate delete_project_repository(repo, opts \\ []), to: Repositories

  @spec change_project_repository(ProjectRepository.t()) :: Ecto.Changeset.t()
  defdelegate change_project_repository(repo \\ %ProjectRepository{}), to: Repositories

  # ── Dashboard / Ownership counts ─────────────────────────────────────────────

  @spec count_domains_without_project() :: non_neg_integer()
  def count_domains_without_project do
    Repo.aggregate(from(d in Ravner.Domains.Domain, where: is_nil(d.project_id)), :count, :id)
  end

  @spec count_projects_without_roles() :: non_neg_integer()
  def count_projects_without_roles do
    Repo.all(
      from(p in Project,
        left_join: pr in ProjectRole,
        on: pr.project_id == p.id,
        group_by: p.id,
        having: count(pr.id) == 0,
        select: count(p.id)
      )
    )
    |> case do
      [cnt] -> cnt
      [] -> 0
    end
  end

  @spec count_people_without_org() :: non_neg_integer()
  def count_people_without_org do
    Repo.aggregate(from(p in Person, where: is_nil(p.organization_id)), :count, :id)
  end

  # ── Digital Landscape & Architecture (delegated to Ravner.Inventory.Architecture) ──

  @spec list_applications(keyword()) :: [Application.t()]
  defdelegate list_applications(opts \\ []), to: Architecture

  @spec get_application!(integer() | String.t()) :: Application.t()
  defdelegate get_application!(id), to: Architecture

  @spec application_owners(Application.t()) :: [Organization.t()]
  defdelegate application_owners(app), to: Architecture

  @spec create_application(map(), keyword()) ::
          {:ok, Application.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_application(attrs \\ %{}, opts \\ []), to: Architecture

  @spec update_application(Application.t(), map(), keyword()) ::
          {:ok, Application.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_application(app, attrs, opts \\ []), to: Architecture

  @spec delete_application(Application.t(), keyword()) ::
          {:ok, Application.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate delete_application(app, opts \\ []), to: Architecture

  @spec list_value_streams(keyword()) :: [ValueStream.t()]
  defdelegate list_value_streams(opts \\ []), to: Architecture

  @spec get_value_stream!(integer() | String.t()) :: ValueStream.t()
  defdelegate get_value_stream!(id), to: Architecture

  @spec create_value_stream(map(), keyword()) ::
          {:ok, ValueStream.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_value_stream(attrs \\ %{}, opts \\ []), to: Architecture

  @spec update_value_stream(ValueStream.t(), map(), keyword()) ::
          {:ok, ValueStream.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_value_stream(stream, attrs, opts \\ []), to: Architecture

  @spec delete_value_stream(ValueStream.t(), keyword()) ::
          {:ok, ValueStream.t()} | {:error, term()}
  defdelegate delete_value_stream(stream, opts \\ []), to: Architecture

  @spec list_business_capabilities(keyword()) :: [BusinessCapability.t()]
  defdelegate list_business_capabilities(opts \\ []), to: Architecture

  @spec get_business_capability!(integer() | String.t()) :: BusinessCapability.t()
  defdelegate get_business_capability!(id), to: Architecture

  @spec create_business_capability(map(), keyword()) ::
          {:ok, BusinessCapability.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_business_capability(attrs \\ %{}, opts \\ []), to: Architecture

  @spec update_business_capability(BusinessCapability.t(), map(), keyword()) ::
          {:ok, BusinessCapability.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_business_capability(cap, attrs, opts \\ []), to: Architecture

  @spec delete_business_capability(BusinessCapability.t(), keyword()) ::
          {:ok, BusinessCapability.t()} | {:error, term()}
  defdelegate delete_business_capability(cap, opts \\ []), to: Architecture

  @spec list_datastores(keyword()) :: [Datastore.t()]
  defdelegate list_datastores(opts \\ []), to: Architecture

  @spec get_datastore!(integer() | String.t()) :: Datastore.t()
  defdelegate get_datastore!(id), to: Architecture

  @spec create_datastore(map(), keyword()) ::
          {:ok, Datastore.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_datastore(attrs \\ %{}, opts \\ []), to: Architecture

  @spec update_datastore(Datastore.t(), map(), keyword()) ::
          {:ok, Datastore.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_datastore(datastore, attrs, opts \\ []), to: Architecture

  @spec delete_datastore(Datastore.t(), keyword()) ::
          {:ok, Datastore.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate delete_datastore(datastore, opts \\ []), to: Architecture

  @spec list_infrastructure_nodes(keyword()) :: [InfrastructureNode.t()]
  defdelegate list_infrastructure_nodes(opts \\ []), to: Architecture

  @spec get_infrastructure_node!(integer() | String.t()) :: InfrastructureNode.t()
  defdelegate get_infrastructure_node!(id), to: Architecture

  @spec create_infrastructure_node(map(), keyword()) ::
          {:ok, InfrastructureNode.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_infrastructure_node(attrs \\ %{}, opts \\ []), to: Architecture

  @spec update_infrastructure_node(InfrastructureNode.t(), map(), keyword()) ::
          {:ok, InfrastructureNode.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_infrastructure_node(node, attrs, opts \\ []), to: Architecture

  @spec delete_infrastructure_node(InfrastructureNode.t(), keyword()) ::
          {:ok, InfrastructureNode.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate delete_infrastructure_node(node, opts \\ []), to: Architecture

  # ── Bulk Classification & Triage ────────────────────────────────────────────

  @spec triage_summary(keyword()) :: BulkClassification.triage_summary()
  defdelegate triage_summary(opts \\ []), to: BulkClassification

  @spec bulk_assign_projects([integer()], map(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, :forbidden | :no_changes | term()}
  defdelegate bulk_assign_projects(ids, attrs, opts \\ []), to: BulkClassification

  @spec bulk_classify_applications([integer()], map(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, :forbidden | :no_changes | term()}
  defdelegate bulk_classify_applications(ids, attrs, opts \\ []), to: BulkClassification

  @spec bulk_assign_repositories([integer()], map(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, :forbidden | :no_changes | term()}
  defdelegate bulk_assign_repositories(ids, attrs, opts \\ []), to: BulkClassification

  @spec list_hosting_environments(keyword()) :: [HostingEnvironment.t()]
  defdelegate list_hosting_environments(opts \\ []), to: Architecture

  @spec get_hosting_environment!(integer() | String.t()) :: HostingEnvironment.t()
  defdelegate get_hosting_environment!(id), to: Architecture

  @spec create_hosting_environment(map(), keyword()) ::
          {:ok, HostingEnvironment.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_hosting_environment(attrs \\ %{}, opts \\ []), to: Architecture

  @spec list_registrars(keyword()) :: [Registrar.t()]
  defdelegate list_registrars(opts \\ []), to: Architecture

  @spec get_registrar!(integer() | String.t()) :: Registrar.t()
  defdelegate get_registrar!(id), to: Architecture

  @spec create_registrar(map(), keyword()) ::
          {:ok, Registrar.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_registrar(attrs \\ %{}, opts \\ []), to: Architecture

  @spec list_network_accesses(keyword()) :: [NetworkAccess.t()]
  defdelegate list_network_accesses(opts \\ []), to: Architecture

  @spec create_network_access(map(), keyword()) ::
          {:ok, NetworkAccess.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_network_access(attrs \\ %{}, opts \\ []), to: Architecture

  @spec list_external_services(keyword()) :: [ExternalService.t()]
  defdelegate list_external_services(opts \\ []), to: Architecture

  @spec create_external_service(map(), keyword()) ::
          {:ok, ExternalService.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_external_service(attrs \\ %{}, opts \\ []), to: Architecture

  @spec list_architecture_constraints(keyword()) :: [ArchitectureConstraint.t()]
  defdelegate list_architecture_constraints(opts \\ []), to: Architecture

  @spec create_architecture_constraint(map(), keyword()) ::
          {:ok, ArchitectureConstraint.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate create_architecture_constraint(attrs \\ %{}, opts \\ []), to: Architecture

  @spec get_architecture_constraint!(integer() | String.t()) :: ArchitectureConstraint.t()
  defdelegate get_architecture_constraint!(id), to: Architecture

  @spec update_architecture_constraint(ArchitectureConstraint.t(), map(), keyword()) ::
          {:ok, ArchitectureConstraint.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate update_architecture_constraint(constraint, attrs, opts \\ []), to: Architecture

  @spec delete_architecture_constraint(ArchitectureConstraint.t(), keyword()) ::
          {:ok, ArchitectureConstraint.t()} | {:error, Ecto.Changeset.t() | atom()}
  defdelegate delete_architecture_constraint(constraint, opts \\ []), to: Architecture

  @spec create_application_value_stream(map(), keyword()) ::
          {:ok, ApplicationValueStream.t()} | {:error, term()}
  defdelegate create_application_value_stream(attrs, opts \\ []), to: Architecture

  @spec create_application_capability(map(), keyword()) ::
          {:ok, ApplicationCapability.t()} | {:error, term()}
  defdelegate create_application_capability(attrs, opts \\ []), to: Architecture

  @spec create_application_external_service(map(), keyword()) ::
          {:ok, ApplicationExternalService.t()} | {:error, term()}
  defdelegate create_application_external_service(attrs, opts \\ []), to: Architecture

  @spec delete_application_external_service(integer(), integer(), keyword()) ::
          :ok | {:error, term()}
  defdelegate delete_application_external_service(app_id, service_id, opts \\ []),
    to: Architecture

  @spec list_upstream_dependencies(integer() | String.t()) :: [
          Ravner.Inventory.ApplicationDependency.t()
        ]
  defdelegate list_upstream_dependencies(app_id), to: Architecture

  @spec list_downstream_dependencies(integer() | String.t()) :: [
          Ravner.Inventory.ApplicationDependency.t()
        ]
  defdelegate list_downstream_dependencies(app_id), to: Architecture

  @spec link_application_dependency(integer(), integer(), keyword()) ::
          {:ok, Ravner.Inventory.ApplicationDependency.t()} | {:error, term()}
  defdelegate link_application_dependency(source_app_id, target_app_id, opts \\ []),
    to: Architecture

  @spec unlink_application_dependency(integer(), keyword()) :: :ok | {:error, term()}
  defdelegate unlink_application_dependency(dependency_id, opts \\ []), to: Architecture

  @spec create_application_documentation_link(map(), keyword()) ::
          {:ok, Ravner.Inventory.ApplicationDocumentationLink.t()} | {:error, term()}
  defdelegate create_application_documentation_link(attrs, opts \\ []), to: Architecture

  @spec delete_application_documentation_link(integer(), keyword()) :: :ok | {:error, term()}
  defdelegate delete_application_documentation_link(link_id, opts \\ []), to: Architecture

  @spec delete_application_value_stream(integer(), integer(), keyword()) ::
          :ok | {:error, term()}
  defdelegate delete_application_value_stream(app_id, value_stream_id, opts \\ []),
    to: Architecture

  @spec delete_application_capability(integer(), integer(), keyword()) ::
          :ok | {:error, term()}
  defdelegate delete_application_capability(app_id, capability_id, opts \\ []), to: Architecture

  @spec list_application_versions(Application.t() | integer() | String.t()) :: [map()]
  defdelegate list_application_versions(app_or_id), to: Architecture

  @spec list_registrar_versions(Registrar.t() | integer() | String.t()) :: [map()]
  defdelegate list_registrar_versions(registrar_or_id), to: Architecture

  @spec list_architecture_constraint_versions(ArchitectureConstraint.t() | integer() | String.t()) ::
          [map()]
  defdelegate list_architecture_constraint_versions(constraint_or_id), to: Architecture

  # ── Internal Helpers ─────────────────────────────────────────────────────────

  defp execute_ash_action(resource_or_record, action_type, attrs, opts, fallback_changeset) do
    AshRunner.execute(
      resource_or_record,
      action_type,
      attrs,
      opts,
      fallback_changeset,
      "Ravner.Inventory"
    )
  end

  # ── Discovery ───────────────────────────────────────────────────────────────

  @spec record_discovery(Ravner.Domains.Domain.t(), map(), keyword()) ::
          {:ok, Ravner.Inventory.DiscoveryNote.t()} | {:error, term()}
  defdelegate record_discovery(domain, params, opts \\ []),
    to: Ravner.Inventory.Discovery,
    as: :record

  @spec list_discovery_notes_for_domain(integer()) :: [Ravner.Inventory.DiscoveryNote.t()]
  defdelegate list_discovery_notes_for_domain(domain_id),
    to: Ravner.Inventory.Discovery,
    as: :list_for_domain

  @spec list_discovery_notes_for_application(integer(), [integer()]) ::
          [Ravner.Inventory.DiscoveryNote.t()]
  defdelegate list_discovery_notes_for_application(application_id, domain_ids),
    to: Ravner.Inventory.Discovery,
    as: :list_for_application

  @spec confirm_discovery_note(Ravner.Inventory.DiscoveryNote.t(), keyword()) ::
          {:ok, Ravner.Inventory.DiscoveryNote.t()} | {:error, term()}
  defdelegate confirm_discovery_note(note, opts \\ []),
    to: Ravner.Inventory.Discovery,
    as: :confirm

  @spec deny_discovery_note(Ravner.Inventory.DiscoveryNote.t(), keyword()) ::
          {:ok, Ravner.Inventory.DiscoveryNote.t()} | {:error, term()}
  defdelegate deny_discovery_note(note, opts \\ []),
    to: Ravner.Inventory.Discovery,
    as: :deny

  @spec list_discovery_notes_waiting_for(map()) :: [Ravner.Inventory.DiscoveryNote.t()]
  defdelegate list_discovery_notes_waiting_for(user),
    to: Ravner.Inventory.Discovery,
    as: :list_waiting_for

  @spec accept_discovery_clue(Ravner.Domains.Domain.t(), integer(), keyword()) ::
          {:ok, Ravner.Inventory.DiscoveryNote.t()} | {:error, term()}
  defdelegate accept_discovery_clue(domain, application_id, opts \\ []),
    to: Ravner.Inventory.Discovery,
    as: :accept_clue

  @spec delete_discovery_note(Ravner.Inventory.DiscoveryNote.t(), keyword()) ::
          :ok | {:error, term()}
  defdelegate delete_discovery_note(note, opts \\ []),
    to: Ravner.Inventory.Discovery,
    as: :delete

  @spec discovery_person_label(map()) :: String.t()
  defdelegate discovery_person_label(person), to: Ravner.Inventory.Discovery, as: :person_label
end
