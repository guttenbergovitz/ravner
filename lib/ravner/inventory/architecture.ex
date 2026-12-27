defmodule Ravner.Inventory.Architecture do
  @moduledoc """
  Sub-context for Digital Landscape & Enterprise Architecture governance resources:
  `Application`, `ValueStream`, `BusinessCapability`, `Datastore`,
  `HostingEnvironment`, `Registrar`, `NetworkAccess`, `ExternalService`,
  `ArchitectureConstraint`, and application join resources.

  Delegated from `Ravner.Inventory`.
  """

  require Ash.Query
  import Ecto.Query

  alias Ravner.Governance.AshRunner

  alias Ravner.Inventory.{
    Application,
    ApplicationDomain,
    ApplicationCapability,
    ApplicationDependency,
    ApplicationDocumentationLink,
    ApplicationExternalService,
    ApplicationValueStream,
    ArchitectureConstraint,
    BusinessCapability,
    Datastore,
    ExternalService,
    HostingEnvironment,
    InfrastructureNode,
    NetworkAccess,
    Registrar,
    ValueStream
  }

  alias Ravner.Repo

  # ── Applications ─────────────────────────────────────────────────────────────

  @spec list_applications(keyword()) :: [Application.t()]
  def list_applications(opts \\ []) do
    domain_ids = Keyword.get(opts, :domain_ids)

    application_ids =
      if is_list(domain_ids) do
        ApplicationDomain
        |> where([ad], ad.domain_id in ^domain_ids)
        |> select([ad], ad.application_id)
        |> Repo.all()
      end

    Application
    |> Ash.Query.sort(name: :asc)
    |> filter_applications_by_options(opts, application_ids)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!(
      [
        :project,
        :hosting_environment,
        :network_access,
        :technical_owner,
        :backup_contact,
        :maintainer_organization,
        :datastores,
        :infrastructure_nodes,
        :domains,
        :repositories
      ],
      AshRunner.auth_opts()
    )
  end

  defp filter_applications_by_options(query, opts, application_ids) do
    query
    |> filter_project_id(Keyword.get(opts, :project_id))
    |> filter_maintainer(Keyword.get(opts, :maintainer_organization_id))
    |> filter_app_type(Keyword.get(opts, :app_type))
    |> filter_application_scope(
      Keyword.get(opts, :project_ids),
      Keyword.get(opts, :technical_owner_id),
      application_ids
    )
    |> filter_application_lifecycle(Keyword.get(opts, :lifecycle_states))
  end

  defp filter_project_id(query, nil), do: query
  defp filter_project_id(query, id), do: Ash.Query.filter(query, project_id == ^id)

  defp filter_maintainer(query, nil), do: query

  defp filter_maintainer(query, id),
    do: Ash.Query.filter(query, maintainer_organization_id == ^id)

  defp filter_app_type(query, nil), do: query
  defp filter_app_type(query, type), do: Ash.Query.filter(query, app_type == ^to_string(type))

  defp filter_application_lifecycle(query, states) when is_list(states),
    do: Ash.Query.filter(query, lifecycle_state in ^states)

  defp filter_application_lifecycle(query, _states), do: query

  defp filter_application_scope(query, nil, nil, nil), do: query

  defp filter_application_scope(query, project_ids, owner_id, application_ids) do
    scope_ids = List.wrap(application_ids)

    case {scope_ids, owner_id} do
      {[], nil} ->
        Ash.Query.filter(query, id in ^[])

      {ids, nil} ->
        Ash.Query.filter(query, id in ^ids or project_id in ^List.wrap(project_ids))

      {[], owner} ->
        Ash.Query.filter(query, technical_owner_id == ^owner)

      {ids, owner} ->
        Ash.Query.filter(
          query,
          id in ^ids or project_id in ^List.wrap(project_ids) or technical_owner_id == ^owner
        )
    end
  end

  @spec get_application!(integer() | String.t()) :: Application.t()
  def get_application!(id) do
    Application
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!(
      [
        :hosting_environment,
        :network_access,
        :technical_owner,
        :backup_contact,
        :maintainer_organization,
        :datastores,
        :infrastructure_nodes,
        project: [organization: [:brand]],
        domains: [:brand, organization: [:brand]],
        repositories: [:technical_owner],
        value_streams: [],
        capabilities: [],
        external_services: [],
        constraints: [],
        documentation_links: []
      ],
      AshRunner.auth_opts()
    )
  end

  @doc """
  Companies that own an application loaded with `get_application!/1`: the one of its project,
  otherwise those of its domains. This is not the company that maintains it.
  """
  @spec application_owners(Application.t()) :: [Ravner.Inventory.Organization.t()]
  def application_owners(%Application{project: %{organization: %{id: _} = org}}), do: [org]

  def application_owners(%Application{domains: domains}) when is_list(domains) do
    for(%{organization: %{id: _} = org} <- domains, do: org) |> Enum.uniq_by(& &1.id)
  end

  def application_owners(_app), do: []

  @spec create_application(map(), keyword()) ::
          {:ok, Application.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_application(attrs \\ %{}, opts \\ []) do
    execute(Application, :create, attrs, opts, Application.changeset(%Application{}, attrs))
  end

  @spec update_application(Application.t(), map(), keyword()) ::
          {:ok, Application.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_application(%Application{} = app, attrs, opts \\ []) do
    execute(app, :update, attrs, opts, Application.changeset(app, attrs))
  end

  @spec delete_application(Application.t(), keyword()) ::
          {:ok, Application.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_application(%Application{} = app, opts \\ []) do
    execute(app, :destroy, %{}, opts, Application.changeset(app, %{}))
  end

  # ── Value Streams ────────────────────────────────────────────────────────────

  @spec list_value_streams(keyword()) :: [ValueStream.t()]
  def list_value_streams(opts \\ []) do
    brand_id = Keyword.get(opts, :brand_id)

    ValueStream
    |> Ash.Query.sort(name: :asc)
    |> then(fn q -> if brand_id, do: Ash.Query.filter(q, brand_id == ^brand_id), else: q end)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!([:brand, :business_owner, :applications], AshRunner.auth_opts())
  end

  @spec get_value_stream!(integer() | String.t()) :: ValueStream.t()
  def get_value_stream!(id) do
    ValueStream
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([:brand, :business_owner, :applications], AshRunner.auth_opts())
  end

  @spec create_value_stream(map(), keyword()) ::
          {:ok, ValueStream.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_value_stream(attrs \\ %{}, opts \\ []) do
    execute(ValueStream, :create, attrs, opts, ValueStream.changeset(%ValueStream{}, attrs))
  end

  @spec update_value_stream(ValueStream.t(), map(), keyword()) ::
          {:ok, ValueStream.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_value_stream(%ValueStream{} = stream, attrs, opts \\ []) do
    execute(stream, :update, attrs, opts, ValueStream.changeset(stream, attrs))
  end

  @spec delete_value_stream(ValueStream.t(), keyword()) ::
          {:ok, ValueStream.t()} | {:error, term()}
  def delete_value_stream(%ValueStream{} = stream, opts \\ []) do
    execute(stream, :destroy, %{}, opts, ValueStream.changeset(stream, %{}))
  end

  # ── Business Capabilities ────────────────────────────────────────────────────

  @spec list_business_capabilities(keyword()) :: [BusinessCapability.t()]
  def list_business_capabilities(_opts \\ []) do
    BusinessCapability
    |> Ash.Query.sort(name: :asc)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!([:applications], AshRunner.auth_opts())
  end

  @spec get_business_capability!(integer() | String.t()) :: BusinessCapability.t()
  def get_business_capability!(id) do
    BusinessCapability
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([:applications], AshRunner.auth_opts())
  end

  @spec create_business_capability(map(), keyword()) ::
          {:ok, BusinessCapability.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_business_capability(attrs \\ %{}, opts \\ []) do
    execute(
      BusinessCapability,
      :create,
      attrs,
      opts,
      BusinessCapability.changeset(%BusinessCapability{}, attrs)
    )
  end

  @spec update_business_capability(BusinessCapability.t(), map(), keyword()) ::
          {:ok, BusinessCapability.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_business_capability(%BusinessCapability{} = cap, attrs, opts \\ []) do
    execute(cap, :update, attrs, opts, BusinessCapability.changeset(cap, attrs))
  end

  @spec delete_business_capability(BusinessCapability.t(), keyword()) ::
          {:ok, BusinessCapability.t()} | {:error, term()}
  def delete_business_capability(%BusinessCapability{} = cap, opts \\ []) do
    execute(cap, :destroy, %{}, opts, BusinessCapability.changeset(cap, %{}))
  end

  # ── Datastores ───────────────────────────────────────────────────────────────

  @spec list_datastores(keyword()) :: [Datastore.t()]
  def list_datastores(opts \\ []) do
    application_id = Keyword.get(opts, :application_id)

    Datastore
    |> Ash.Query.sort(name: :asc)
    |> then(fn q ->
      if application_id, do: Ash.Query.filter(q, application_id == ^application_id), else: q
    end)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!([:application, :hosting_environment], AshRunner.auth_opts())
  end

  @spec get_datastore!(integer() | String.t()) :: Datastore.t()
  def get_datastore!(id) do
    Datastore
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([:application, :hosting_environment], AshRunner.auth_opts())
  end

  @spec create_datastore(map(), keyword()) ::
          {:ok, Datastore.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_datastore(attrs \\ %{}, opts \\ []) do
    execute(Datastore, :create, attrs, opts, Datastore.changeset(%Datastore{}, attrs))
  end

  @spec update_datastore(Datastore.t(), map(), keyword()) ::
          {:ok, Datastore.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_datastore(%Datastore{} = datastore, attrs, opts \\ []) do
    execute(datastore, :update, attrs, opts, Datastore.changeset(datastore, attrs))
  end

  @spec delete_datastore(Datastore.t(), keyword()) ::
          {:ok, Datastore.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_datastore(%Datastore{} = datastore, opts \\ []) do
    execute(datastore, :destroy, %{}, opts, Datastore.changeset(datastore, %{}))
  end

  # ── Infrastructure Nodes ────────────────────────────────────────────────────

  @spec list_infrastructure_nodes(keyword()) :: [InfrastructureNode.t()]
  def list_infrastructure_nodes(opts \\ []) do
    application_id = Keyword.get(opts, :application_id)

    InfrastructureNode
    |> Ash.Query.sort(name: :asc)
    |> then(fn q ->
      if application_id, do: Ash.Query.filter(q, application_id == ^application_id), else: q
    end)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!([:application, :hosting_environment], AshRunner.auth_opts())
  end

  @spec get_infrastructure_node!(integer() | String.t()) :: InfrastructureNode.t()
  def get_infrastructure_node!(id) do
    InfrastructureNode
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([:application, :hosting_environment], AshRunner.auth_opts())
  end

  @spec create_infrastructure_node(map(), keyword()) ::
          {:ok, InfrastructureNode.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_infrastructure_node(attrs \\ %{}, opts \\ []) do
    execute(
      InfrastructureNode,
      :create,
      attrs,
      opts,
      InfrastructureNode.changeset(%InfrastructureNode{}, attrs)
    )
  end

  @spec update_infrastructure_node(InfrastructureNode.t(), map(), keyword()) ::
          {:ok, InfrastructureNode.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_infrastructure_node(%InfrastructureNode{} = node, attrs, opts \\ []) do
    execute(node, :update, attrs, opts, InfrastructureNode.changeset(node, attrs))
  end

  @spec delete_infrastructure_node(InfrastructureNode.t(), keyword()) ::
          {:ok, InfrastructureNode.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_infrastructure_node(%InfrastructureNode{} = node, opts \\ []) do
    execute(node, :destroy, %{}, opts, InfrastructureNode.changeset(node, %{}))
  end

  # ── Hosting Environments & Registrars ────────────────────────────────────────

  @spec list_hosting_environments(keyword()) :: [HostingEnvironment.t()]
  def list_hosting_environments(_opts \\ []) do
    HostingEnvironment
    |> Ash.Query.sort(name: :asc)
    |> Ash.read!(AshRunner.auth_opts())
  end

  @spec get_hosting_environment!(integer() | String.t()) :: HostingEnvironment.t()
  def get_hosting_environment!(id) do
    HostingEnvironment
    |> Ash.get!(id, AshRunner.auth_opts())
  end

  @spec create_hosting_environment(map(), keyword()) ::
          {:ok, HostingEnvironment.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_hosting_environment(attrs \\ %{}, opts \\ []) do
    execute(
      HostingEnvironment,
      :create,
      attrs,
      opts,
      HostingEnvironment.changeset(%HostingEnvironment{}, attrs)
    )
  end

  @spec list_registrars(keyword()) :: [Registrar.t()]
  def list_registrars(_opts \\ []) do
    Registrar
    |> Ash.Query.sort(name: :asc)
    |> Ash.read!(AshRunner.auth_opts())
  end

  @spec get_registrar!(integer() | String.t()) :: Registrar.t()
  def get_registrar!(id) do
    Registrar
    |> Ash.get!(id, AshRunner.auth_opts())
  end

  @spec create_registrar(map(), keyword()) ::
          {:ok, Registrar.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_registrar(attrs \\ %{}, opts \\ []) do
    execute(Registrar, :create, attrs, opts, Registrar.changeset(%Registrar{}, attrs))
  end

  @spec list_network_accesses(keyword()) :: [NetworkAccess.t()]
  def list_network_accesses(_opts \\ []) do
    NetworkAccess
    |> Ash.Query.sort(name: :asc)
    |> Ash.read!(AshRunner.auth_opts())
  end

  @spec create_network_access(map(), keyword()) ::
          {:ok, NetworkAccess.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_network_access(attrs \\ %{}, opts \\ []) do
    execute(
      NetworkAccess,
      :create,
      attrs,
      opts,
      NetworkAccess.changeset(%NetworkAccess{}, attrs)
    )
  end

  @spec list_external_services(keyword()) :: [ExternalService.t()]
  def list_external_services(_opts \\ []) do
    ExternalService
    |> Ash.Query.sort(name: :asc)
    |> Ash.read!(AshRunner.auth_opts())
  end

  @spec create_external_service(map(), keyword()) ::
          {:ok, ExternalService.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_external_service(attrs \\ %{}, opts \\ []) do
    execute(
      ExternalService,
      :create,
      attrs,
      opts,
      ExternalService.changeset(%ExternalService{}, attrs)
    )
  end

  # ── Architecture Constraints (Policy-as-Code) ────────────────────────────────

  @spec list_architecture_constraints(keyword()) :: [ArchitectureConstraint.t()]
  def list_architecture_constraints(opts \\ []) do
    application_id = Keyword.get(opts, :application_id)

    ArchitectureConstraint
    |> Ash.Query.sort(name: :asc)
    |> then(fn q ->
      if application_id, do: Ash.Query.filter(q, application_id == ^application_id), else: q
    end)
    |> Ash.read!(AshRunner.auth_opts())
    |> Ash.load!([:application], AshRunner.auth_opts())
  end

  @spec create_architecture_constraint(map(), keyword()) ::
          {:ok, ArchitectureConstraint.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_architecture_constraint(attrs \\ %{}, opts \\ []) do
    execute(
      ArchitectureConstraint,
      :create,
      attrs,
      opts,
      ArchitectureConstraint.changeset(%ArchitectureConstraint{}, attrs)
    )
  end

  @spec get_architecture_constraint!(integer() | String.t()) :: ArchitectureConstraint.t()
  def get_architecture_constraint!(id) do
    ArchitectureConstraint
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([:application], AshRunner.auth_opts())
  end

  @spec update_architecture_constraint(ArchitectureConstraint.t(), map(), keyword()) ::
          {:ok, ArchitectureConstraint.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_architecture_constraint(%ArchitectureConstraint{} = constraint, attrs, opts \\ []) do
    execute(
      constraint,
      :update,
      attrs,
      opts,
      ArchitectureConstraint.changeset(constraint, attrs)
    )
  end

  @spec delete_architecture_constraint(ArchitectureConstraint.t(), keyword()) ::
          {:ok, ArchitectureConstraint.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_architecture_constraint(%ArchitectureConstraint{} = constraint, opts \\ []) do
    execute(
      constraint,
      :destroy,
      %{},
      opts,
      ArchitectureConstraint.changeset(constraint, %{})
    )
  end

  # ── Application Join Resources ───────────────────────────────────────────────

  @spec create_application_value_stream(map(), keyword()) ::
          {:ok, ApplicationValueStream.t()} | {:error, term()}
  def create_application_value_stream(attrs, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    ApplicationValueStream
    |> Ash.Changeset.for_create(:create, attrs, actor: actor)
    |> Ash.create()
  end

  @spec create_application_capability(map(), keyword()) ::
          {:ok, ApplicationCapability.t()} | {:error, term()}
  def create_application_capability(attrs, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    ApplicationCapability
    |> Ash.Changeset.for_create(:create, attrs, actor: actor)
    |> Ash.create()
  end

  @spec create_application_external_service(map(), keyword()) ::
          {:ok, ApplicationExternalService.t()} | {:error, term()}
  def create_application_external_service(attrs, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    ApplicationExternalService
    |> Ash.Changeset.for_create(:create, attrs, actor: actor)
    |> Ash.create()
  end

  @spec delete_application_external_service(integer(), integer(), keyword()) ::
          :ok | {:error, term()}
  def delete_application_external_service(app_id, service_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    case ApplicationExternalService
         |> Ash.Query.filter(application_id == ^app_id and external_service_id == ^service_id)
         |> Ash.read_one(AshRunner.auth_opts()) do
      {:ok, %ApplicationExternalService{} = join} -> Ash.destroy(join, actor: actor)
      _ -> {:error, :not_found}
    end
  end

  @spec delete_application_value_stream(integer(), integer(), keyword()) ::
          :ok | {:error, term()}
  def delete_application_value_stream(app_id, value_stream_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    case ApplicationValueStream
         |> Ash.Query.filter(application_id == ^app_id and value_stream_id == ^value_stream_id)
         |> Ash.read_one(AshRunner.auth_opts()) do
      {:ok, %ApplicationValueStream{} = join} -> Ash.destroy(join, actor: actor)
      _ -> {:error, :not_found}
    end
  end

  @spec delete_application_capability(integer(), integer(), keyword()) ::
          :ok | {:error, term()}
  def delete_application_capability(app_id, capability_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    case ApplicationCapability
         |> Ash.Query.filter(
           application_id == ^app_id and business_capability_id == ^capability_id
         )
         |> Ash.read_one(AshRunner.auth_opts()) do
      {:ok, %ApplicationCapability{} = join} -> Ash.destroy(join, actor: actor)
      _ -> {:error, :not_found}
    end
  end

  @spec list_upstream_dependencies(integer() | String.t()) :: [ApplicationDependency.t()]
  def list_upstream_dependencies(app_id) do
    ApplicationDependency
    |> Ash.Query.filter(source_application_id == ^app_id)
    |> Ash.Query.sort(dependency_type: :asc, id: :asc)
    |> Ash.Query.load([:target_application])
    |> Ash.read!(AshRunner.auth_opts())
  end

  @spec list_downstream_dependencies(integer() | String.t()) :: [ApplicationDependency.t()]
  def list_downstream_dependencies(app_id) do
    ApplicationDependency
    |> Ash.Query.filter(target_application_id == ^app_id)
    |> Ash.Query.sort(dependency_type: :asc, id: :asc)
    |> Ash.Query.load([:source_application])
    |> Ash.read!(AshRunner.auth_opts())
  end

  @spec link_application_dependency(integer(), integer(), keyword()) ::
          {:ok, ApplicationDependency.t()} | {:error, term()}
  def link_application_dependency(source_app_id, target_app_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    dependency_type = Keyword.get(opts, :dependency_type, "api")
    notes = Keyword.get(opts, :notes)

    ApplicationDependency
    |> Ash.Changeset.for_create(
      :create,
      %{
        source_application_id: source_app_id,
        target_application_id: target_app_id,
        dependency_type: dependency_type,
        notes: notes
      },
      actor: actor
    )
    |> Ash.create()
    |> normalize_dependency_result()
  end

  @spec unlink_application_dependency(integer(), keyword()) :: :ok | {:error, term()}
  def unlink_application_dependency(dependency_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    case Ash.get(ApplicationDependency, dependency_id, AshRunner.auth_opts()) do
      {:ok, %ApplicationDependency{} = dep} ->
        dep |> Ash.destroy(actor: actor) |> normalize_dependency_result()

      _ ->
        {:error, :not_found}
    end
  end

  @spec create_application_documentation_link(map(), keyword()) ::
          {:ok, ApplicationDocumentationLink.t()} | {:error, term()}
  def create_application_documentation_link(attrs, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    ApplicationDocumentationLink
    |> Ash.Changeset.for_create(:create, attrs, actor: actor)
    |> Ash.create()
    |> normalize_dependency_result()
  end

  @spec delete_application_documentation_link(integer(), keyword()) :: :ok | {:error, term()}
  def delete_application_documentation_link(link_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    case Ash.get(ApplicationDocumentationLink, link_id, AshRunner.auth_opts()) do
      {:ok, %ApplicationDocumentationLink{} = link} ->
        link |> Ash.destroy(actor: actor) |> normalize_dependency_result()

      _ ->
        {:error, :not_found}
    end
  end

  defp normalize_dependency_result({:error, %Ash.Error.Forbidden{}}), do: {:error, :forbidden}
  defp normalize_dependency_result(other), do: other

  # ── Paper Trail Auditing for Digital Landscape ───────────────────────────────

  @spec list_application_versions(Application.t() | integer() | String.t()) :: [map()]
  def list_application_versions(%Application{id: id}), do: list_application_versions(id)

  def list_application_versions(id) when is_binary(id),
    do: list_application_versions(String.to_integer(id))

  def list_application_versions(id) when is_integer(id),
    do: AshRunner.list_versions(Application.Version, id, load: [:actor])

  @spec list_registrar_versions(Registrar.t() | integer() | String.t()) :: [map()]
  def list_registrar_versions(%Registrar{id: id}), do: list_registrar_versions(id)

  def list_registrar_versions(id) when is_binary(id),
    do: list_registrar_versions(String.to_integer(id))

  def list_registrar_versions(id) when is_integer(id),
    do: AshRunner.list_versions(Registrar.Version, id, load: [:actor])

  @spec list_architecture_constraint_versions(ArchitectureConstraint.t() | integer() | String.t()) ::
          [map()]
  def list_architecture_constraint_versions(%ArchitectureConstraint{id: id}),
    do: list_architecture_constraint_versions(id)

  def list_architecture_constraint_versions(id) when is_binary(id),
    do: list_architecture_constraint_versions(String.to_integer(id))

  def list_architecture_constraint_versions(id) when is_integer(id),
    do: AshRunner.list_versions(ArchitectureConstraint.Version, id, load: [:actor])

  defp execute(resource_or_record, action_type, attrs, opts, fallback_changeset) do
    AshRunner.execute(
      resource_or_record,
      action_type,
      attrs,
      opts,
      fallback_changeset,
      "Ravner.Inventory"
    )
  end
end
