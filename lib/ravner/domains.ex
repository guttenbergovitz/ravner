defmodule Ravner.Domains do
  @moduledoc """
  Core domain inventory and lifecycle management context.

  This module serves as the primary boundary for digital asset governance and discovery data.
  It strictly follows Ravner's **Stop Line** hybrid architecture:

  - **Governance Operations (Ash Layer)**:
    Domain creation (`create_domain/2`), updates (`update_domain/3`), deletion (`delete_domain/2`),
    ownership assignments (`assign_domain_brand/3`, `assign_domain_organization/3`, `assign_domain_project/3`),
    and lifecycle transitions (`set_domain_lifecycle/3`, `bulk_set_lifecycle/3`) are routed through
    Ash Framework actions. These enforce RBAC policies (`Ash.Policy.Authorizer`) and produce compliance
    audit records (`AshPaperTrail.Resource`).

  - **Runtime & High-Volume Paths (Pure Ecto / Repo Layer)**:
    Technical scanner status (`record_technical_status/2`), facet counts (`facets/1`), paginated filtering,
    and bulk discovery ingestion (`sync_dns_records/2`, `sync_tech_evidence/2`, `sync_discovered_urls/2`)
    bypass Ash entirely to ensure high I/O throughput and eliminate object allocation overhead.
  """

  require Logger
  require Ash.Query

  import Ecto.Query, warn: false

  alias Ravner.Domains.{
    BulkImport,
    ContactResolver,
    Domain,
    DomainMetadata,
    DomainTag,
    Query,
    SyncCoordinator
  }

  alias Ravner.Governance.AshRunner
  alias Ravner.Repo

  # Domains

  @doc """
  Returns all domain IDs matching the given filter criteria without pagination.
  """
  @spec ids_matching_filters(keyword()) :: [integer()]
  defdelegate ids_matching_filters(opts \\ []), to: Query

  @doc """
  Updates multiple domains by their IDs.
  """
  @spec bulk_update([integer()], map()) :: {:ok, integer()}
  def bulk_update(ids, attrs) when is_list(ids) and is_map(attrs) do
    now = DateTime.utc_now(:second)
    updates = attrs |> Map.put(:updated_at, now) |> Map.to_list()

    {count, _} =
      Domain
      |> where([d], d.id in ^ids)
      |> Repo.update_all(set: updates)

    {:ok, count}
  end

  @doc """
  Sets a domain lifecycle state through the governance action layer.
  """
  @spec set_domain_lifecycle(Domain.t(), atom() | String.t(), keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def set_domain_lifecycle(%Domain{} = domain, lifecycle, opts \\ []) do
    attrs = %{lifecycle_state: normalize_atom(lifecycle)}
    execute_ash_action(domain, :set_lifecycle, attrs, opts, Domain.changeset(domain, attrs))
  end

  @doc """
  Assigns a domain to a project and derives organization/brand ownership.
  """
  @spec assign_domain_project(Domain.t() | integer() | String.t(), integer() | nil, keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def assign_domain_project(%Domain{} = domain, project_id, opts) do
    attrs = project_assignment_attrs(project_id)
    execute_ash_action(domain, :assign_project, attrs, opts, Domain.changeset(domain, attrs))
  end

  def assign_domain_project(domain_id, project_id, opts)
      when is_integer(domain_id) or is_binary(domain_id) do
    domain = get_domain!(domain_id)
    assign_domain_project(domain, project_id, opts)
  end

  def assign_domain_project(domain_or_id, project_id),
    do: assign_domain_project(domain_or_id, project_id, [])

  @doc """
  Assigns a domain to a brand and clears lower-level ownership when needed.
  """
  @spec assign_domain_brand(Domain.t(), integer() | nil, keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def assign_domain_brand(%Domain{} = domain, brand_id, opts \\ []) do
    attrs = %{brand_id: brand_id, organization_id: nil, project_id: nil}
    execute_ash_action(domain, :assign_brand, attrs, opts, Domain.changeset(domain, attrs))
  end

  @doc """
  Assigns a domain to an organization and derives brand ownership.
  """
  @spec assign_domain_organization(Domain.t(), integer() | nil, keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def assign_domain_organization(%Domain{} = domain, organization_id, opts \\ []) do
    attrs = organization_assignment_attrs(organization_id)

    execute_ash_action(
      domain,
      :assign_organization,
      attrs,
      opts,
      Domain.changeset(domain, attrs)
    )
  end

  @doc """
  Sets lifecycle for multiple domains through Ash governance actions.
  """
  @spec bulk_set_lifecycle([integer()], atom(), keyword()) :: {:ok, integer()} | {:error, any()}
  def bulk_set_lifecycle(ids, lifecycle, opts \\ []) when is_list(ids) do
    bulk_apply(ids, fn domain -> set_domain_lifecycle(domain, lifecycle, opts) end)
  end

  @doc """
  Assigns ownership for multiple domains through Ash governance actions.
  """
  @spec bulk_assign([integer()], :brand | :org | :project, integer(), keyword()) ::
          {:ok, integer()} | {:error, any()}
  def bulk_assign(ids, type, target_id, opts \\ []) when is_list(ids) do
    bulk_apply(ids, fn domain ->
      case type do
        :brand -> assign_domain_brand(domain, target_id, opts)
        :org -> assign_domain_organization(domain, target_id, opts)
        :project -> assign_domain_project(domain, target_id, opts)
      end
    end)
  end

  @doc """
  Mounts multiple domains onto a target Application via `application_domains`
  with full Ash authorization and idempotent handling for already-mounted domains.
  """
  @spec bulk_attach_application([integer()], integer(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, :forbidden | term()}
  def bulk_attach_application(domain_ids, application_id, opts \\ [])
      when is_list(domain_ids) and is_integer(application_id) do
    domain_ids
    |> Enum.uniq()
    |> Enum.reduce_while({:ok, 0}, fn domain_id, {:ok, count} ->
      case Ravner.Inventory.link_application_domain(application_id, domain_id, opts) do
        {:ok, _} -> {:cont, {:ok, count + 1}}
        {:error, :forbidden} -> {:halt, {:error, :forbidden}}
        {:error, _changeset} -> {:cont, {:ok, count + 1}}
      end
    end)
  end

  @domain_action_atoms [
    :create,
    :update,
    :destroy,
    :set_lifecycle,
    :assign_brand,
    :assign_organization,
    :assign_project,
    :assign_contacts
  ]

  @doc """
  Assigns project manager and product owner contacts to a domain through Ash governance actions.
  """
  @spec assign_domain_contacts(Domain.t(), map(), keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def assign_domain_contacts(%Domain{} = domain, attrs, opts \\ []) do
    attrs_to_save =
      attrs
      |> Map.take([:pm_email, :po_email, "pm_email", "po_email"])
      |> Enum.into(%{}, fn
        {k, v} when is_binary(k) -> {String.to_existing_atom(k), v}
        {k, v} -> {k, v}
      end)

    execute_ash_action(
      domain,
      :assign_contacts,
      attrs_to_save,
      opts,
      Domain.changeset(domain, attrs_to_save)
    )
  end

  # ─── Contact Resolution (delegated to ContactResolver) ──────────────────────

  @doc "Resolves candidate team members (PM, PO, full team) from assigned project."
  @spec project_team_candidates(Domain.t() | integer() | String.t() | nil) :: %{
          pm: [map()],
          po: [map()],
          all: [map()]
        }
  defdelegate project_team_candidates(domain_or_project_id), to: ContactResolver

  @doc "Returns PM/PO candidates including project team, org members, and users."
  @spec contact_candidates(Domain.t() | integer() | String.t() | nil) :: %{
          pm_candidates: [map()],
          po_candidates: [map()],
          all_candidates: [map()]
        }
  defdelegate contact_candidates(domain_or_id), to: ContactResolver

  @doc "Finds a Person entity matching the given email address."
  @spec find_person_by_email(String.t() | nil) :: Ravner.Inventory.Person.t() | nil
  defdelegate find_person_by_email(email), to: ContactResolver

  @doc """
  Lists all governance audit versions recorded by AshPaperTrail for the specified domain.
  Returns versions ordered from newest to oldest.
  """
  @spec list_domain_versions(Domain.t() | integer() | String.t()) :: [map()]
  def list_domain_versions(%Domain{id: id}), do: list_domain_versions(id)

  def list_domain_versions(domain_id) when is_binary(domain_id) do
    list_domain_versions(String.to_integer(domain_id))
  end

  def list_domain_versions(domain_id) when is_integer(domain_id) do
    _ = @domain_action_atoms
    AshRunner.list_versions(Domain.Version, domain_id, load: [:actor])
  end

  @doc """
  Records scanner-observed technical status without changing governance lifecycle.
  """
  @spec record_technical_status(Domain.t() | integer() | String.t(), atom()) :: {:ok, integer()}
  def record_technical_status(%Domain{id: id}, status), do: record_technical_status(id, status)

  def record_technical_status(id, status)
      when status in [:unknown, :reachable, :redirect, :insecure, :error] do
    record_scanner_domain_update(id, %{technical_status: status})
  end

  @doc """
  Records scanner-maintained domain fields without invoking governance actions.
  """
  @spec record_scanner_domain_update(Domain.t() | integer() | String.t(), map()) ::
          {:ok, integer()}
  def record_scanner_domain_update(%Domain{id: id}, attrs),
    do: record_scanner_domain_update(id, attrs)

  def record_scanner_domain_update(id, attrs) when is_map(attrs) do
    allowed_attrs =
      attrs
      |> Map.take([
        :technical_status,
        :url,
        :parent_domain_id,
        :lifecycle_state,
        :redirect_target_url,
        :redirect_target_domain_id
      ])
      |> Map.put(:updated_at, DateTime.utc_now(:second))
      |> Map.to_list()

    {count, _} =
      Domain
      |> where([d], d.id == ^id)
      |> Repo.update_all(set: allowed_attrs)

    {:ok, count}
  end

  @doc """
  Records redirect lifecycle state from scanner detection.

  Determines if redirect is internal (target exists in our DB) or external.
  Only updates if domain is not already in a redirect state (avoids overwriting manual assignments).
  """
  def record_redirect_lifecycle(%Domain{} = domain, final_url) when is_binary(final_url) do
    # Skip if already in a redirect state (user may have manually set it)
    if domain.lifecycle_state in [:redirect_internal, :redirect_external] do
      {:ok, :already_redirect}
    else
      target_host = extract_host_from_url(final_url)

      case get_domain_by_hostname(target_host) do
        %Domain{id: target_id} ->
          record_scanner_domain_update(domain, %{
            lifecycle_state: :redirect_internal,
            redirect_target_url: final_url,
            redirect_target_domain_id: target_id
          })

        nil ->
          record_scanner_domain_update(domain, %{
            lifecycle_state: :redirect_external,
            redirect_target_url: final_url,
            redirect_target_domain_id: nil
          })
      end
    end
  end

  def record_redirect_lifecycle(_domain, _final_url), do: {:ok, :no_url}

  @doc """
  Gets a domain by its hostname (name field).
  """
  def get_domain_by_hostname(nil), do: nil
  def get_domain_by_hostname(""), do: nil

  def get_domain_by_hostname(hostname) when is_binary(hostname) do
    # Normalize: remove www. prefix
    normalized = String.replace_prefix(hostname, "www.", "")

    Domain
    |> where([d], d.name == ^normalized or d.name == ^hostname)
    |> limit(1)
    |> Repo.one()
  end

  defp extract_host_from_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{host: host} when is_binary(host) -> host
      _ -> nil
    end
  end

  @doc """
  Deletes domains by their IDs in bulk.
  ...
  """
  @spec bulk_delete([integer()], keyword()) ::
          {:ok, non_neg_integer()} | {:error, :actor_required | :forbidden | term()}
  def bulk_delete(ids, opts \\ []) when is_list(ids) do
    actor = Keyword.get(opts, :actor)

    if is_nil(actor) do
      {:error, :actor_required}
    else
      scope = Ravner.Accounts.Scope.for_user(actor)

      ids
      |> list_domains_by_ids(scope: scope)
      |> Enum.reduce_while({:ok, 0}, fn domain, {:ok, count} ->
        case delete_domain(domain, actor: actor) do
          {:ok, _} -> {:cont, {:ok, count + 1}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end
  end

  @doc """
  Returns dynamic facet counts for the given filters.
  Used for the modern faceted search sidebar.
  """
  @spec get_facet_counts(keyword()) :: %{
          lifecycle: [{atom(), integer()}],
          technical_status: [{atom(), integer()}],
          brands: [{integer(), String.t(), integer()}],
          organizations: [{integer(), String.t(), integer()}],
          projects: [{integer(), String.t(), integer()}],
          technologies: [{String.t(), map()}]
        }
  defdelegate get_facet_counts(opts \\ []), to: Query

  @doc "Returns a paginated list of domains matching the given filters."
  @spec list_domains_filtered(keyword()) :: %{
          domains: [Domain.t()],
          page: integer(),
          total_pages: integer(),
          total: integer(),
          page_size: integer()
        }
  defdelegate list_domains_filtered(opts \\ []), to: Query

  @doc "Returns all domains matching the given filters, without pagination."
  @spec list_domains_filtered_all(keyword()) :: [Domain.t()]
  defdelegate list_domains_filtered_all(opts \\ []), to: Query

  @doc "Preset listing views (`:needs_attention`, `:ssl_expiring`, `:unreachable`, `:no_brand`)."
  defdelegate quick_views(), to: Query

  @doc "Counts per quick view under the other active filters."
  defdelegate quick_view_counts(opts \\ []), to: Query

  @spec suggest_domains(String.t() | term(), integer() | keyword(), keyword()) :: [String.t()]
  defdelegate suggest_domains(query, limit_or_opts \\ 5, opts \\ []), to: Query

  @spec list_domains_with_preloads() :: [Domain.t()]
  def list_domains_with_preloads do
    Domain
    |> where(type: :domain)
    |> Repo.all()
    |> Ash.load!(
      [:parent_domain, :subdomains, :domain_tags, :domain_metadata],
      AshRunner.auth_opts()
    )
  end

  @spec get_domain!(integer() | String.t()) :: Domain.t()
  def get_domain!(id), do: Repo.get!(Domain, id)

  @spec get_domain_with_preloads!(integer() | String.t()) :: Domain.t()
  def get_domain_with_preloads!(id) do
    Domain
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!(
      [
        :parent_domain,
        :domain_tags,
        :domain_metadata,
        :dns_records,
        :tech_evidence,
        :discovered_urls,
        :registrar,
        application: [:hosting_environment, :datastores],
        project: [:project_manager, :product_owner],
        brand: [:brand_manager],
        organization: [:manager],
        subdomains: [:domain_metadata]
      ],
      AshRunner.auth_opts()
    )
  end

  @doc "Builds 3-tier governance escalation hierarchy (Project → Organization → Brand)."
  defdelegate domain_escalation_chain(domain), to: ContactResolver

  @spec get_domain_with_subdomains!(integer() | String.t()) :: Domain.t()
  def get_domain_with_subdomains!(id) do
    Domain
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([subdomains: [:domain_metadata]], AshRunner.auth_opts())
  end

  @spec list_domains_by_ids([integer()], keyword()) :: [Domain.t()]
  def list_domains_by_ids(ids, opts \\ []) when is_list(ids) do
    scope = Keyword.get(opts, :scope)

    Domain
    |> where([d], d.id in ^ids)
    |> Query.filter_by_scope(scope)
    |> Repo.all()
    |> Ash.load!([:subdomains], AshRunner.auth_opts())
  end

  @spec list_domains_with_subdomains([integer()]) :: [Domain.t()]
  def list_domains_with_subdomains(ids) when is_list(ids) do
    Domain
    |> where([d], d.id in ^ids)
    |> Repo.all()
    |> Ash.load!([:parent_domain, subdomains: :domain_metadata], AshRunner.auth_opts())
  end

  @doc """
  Preloads domain_metadata for all subdomains of given domain(s).
  Used for lazy-loading when expanding domains in the listing.
  """
  @spec preload_subdomain_metadata([Domain.t()] | Domain.t()) :: [Domain.t()] | Domain.t()
  def preload_subdomain_metadata(domains) when is_list(domains) do
    Ash.load!(domains, [subdomains: :domain_metadata], AshRunner.auth_opts())
  end

  def preload_subdomain_metadata(%Domain{} = domain) do
    Ash.load!(domain, [subdomains: :domain_metadata], AshRunner.auth_opts())
  end

  @spec create_domain(map(), keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_domain(attrs \\ %{}, opts \\ []) do
    execute_ash_action(Domain, :create, attrs, opts, Domain.changeset(%Domain{}, attrs))
  end

  @spec update_domain(Domain.t(), map(), keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_domain(%Domain{} = domain, attrs, opts \\ []) do
    execute_ash_action(domain, :update, attrs, opts, Domain.changeset(domain, attrs))
  end

  @spec update_domain_with_project(Domain.t(), integer() | nil, keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_domain_with_project(%Domain{} = domain, project_id, opts \\ []) do
    assign_domain_project(domain, project_id, opts)
  end

  @spec delete_domain(Domain.t(), keyword()) ::
          {:ok, Domain.t()} | {:error, Ecto.Changeset.t() | atom()}
  def delete_domain(%Domain{} = domain, opts \\ []) do
    execute_ash_action(domain, :destroy, %{}, opts, Domain.changeset(domain, %{}))
  end

  @spec change_domain(Domain.t(), map()) :: Ecto.Changeset.t()
  def change_domain(%Domain{} = domain, attrs \\ %{}) do
    Domain.changeset(domain, attrs)
  end

  @spec find_domain_by_name(String.t()) :: Domain.t() | nil
  def find_domain_by_name(name) do
    Repo.get_by(Domain, name: name)
  end

  # Domain Tags

  @spec list_domain_tags(integer()) :: [DomainTag.t()]
  def list_domain_tags(domain_id) do
    DomainTag
    |> where([t], t.domain_id == ^domain_id and is_nil(t.removed_at))
    |> Repo.all()
  end

  @spec add_tag(integer(), String.t()) :: {:ok, DomainTag.t()} | {:error, Ecto.Changeset.t()}
  def add_tag(domain_id, tag) do
    %DomainTag{}
    |> DomainTag.changeset(%{domain_id: domain_id, tag: tag})
    |> Repo.insert()
  end

  @spec remove_tag(integer()) :: {:ok, DomainTag.t()} | {:error, Ecto.Changeset.t()}
  def remove_tag(tag_id) do
    Repo.get!(DomainTag, tag_id)
    |> DomainTag.changeset(%{removed_at: DateTime.utc_now()})
    |> Repo.update()
  end

  # Bulk Import (delegated to Ravner.Domains.BulkImport)

  @doc """
  Parses a newline-separated string of domain names and bulk-imports them.
  """
  @spec bulk_import(String.t(), keyword()) :: %{
          added: [String.t()],
          skipped: [String.t()],
          ignored: [{String.t(), term()}],
          file_dupes: [String.t()]
        }
  defdelegate bulk_import(text, opts \\ []), to: BulkImport

  # Domain Metadata

  @spec get_domain_metadata(integer() | String.t()) :: DomainMetadata.t() | nil
  def get_domain_metadata(domain_id) do
    Repo.get_by(DomainMetadata, domain_id: domain_id)
  end

  @doc """
  Inserts or updates the metadata row for `domain_id`.

  Implemented as a single atomic `INSERT ... ON CONFLICT DO UPDATE`
  against the `unique_index(:domain_metadata, [:domain_id])`. Replaces
  ONLY the fields explicitly set by the caller (plus `:updated_at`),
  matching the previous get-then-update behaviour where fields absent
  from `attrs` were preserved on the existing row.

  This eliminates the race window between the previous `get_by` and
  `Repo.insert/update` calls — two concurrent scans for the same
  domain_id can no longer race to insert a duplicate row or clobber
  each other's writes.
  """
  @spec upsert_domain_metadata(integer() | String.t(), map(), keyword()) ::
          {:ok, DomainMetadata.t()} | {:error, any()}
  def upsert_domain_metadata(domain_id, attrs, opts \\ [])

  def upsert_domain_metadata(domain_id, attrs, _opts) when is_map(attrs) do
    now = DateTime.utc_now(:second)

    attrs =
      attrs
      |> Map.put(:domain_id, domain_id)
      |> Map.put(:inserted_at, now)
      |> Map.put(:updated_at, now)

    changeset = DomainMetadata.changeset(%DomainMetadata{}, attrs)

    if changeset.valid? do
      # Ensure all explicitly provided attrs are persisted and included in replace_fields on conflict,
      # even if the value matches the struct default (which Ecto cast would otherwise drop).
      known_fields = DomainMetadata.__schema__(:fields)

      explicit_attrs =
        known_fields
        |> Enum.reject(&(&1 in [:id, :domain_id, :inserted_at, :updated_at]))
        |> Enum.filter(fn field ->
          Map.has_key?(attrs, field) or Map.has_key?(attrs, to_string(field))
        end)
        |> Map.new(fn field ->
          {field, resolve_metadata_attr(changeset.changes, attrs, field)}
        end)

      changes =
        changeset.changes
        |> Map.merge(explicit_attrs)
        |> Map.put(:inserted_at, now)
        |> Map.put(:updated_at, now)

      replace_fields =
        changes
        |> Map.keys()
        |> Enum.reject(&(&1 in [:id, :domain_id, :inserted_at]))

      drift_check? =
        Map.has_key?(explicit_attrs, :ip_v4) or Map.has_key?(explicit_attrs, :hosting_platform)

      prev_meta =
        if drift_check?, do: Repo.get_by(DomainMetadata, domain_id: domain_id), else: nil

      Repo.insert_all(DomainMetadata, [changes],
        on_conflict: {:replace, replace_fields},
        conflict_target: [:domain_id]
      )

      saved = Repo.get_by!(DomainMetadata, domain_id: domain_id)
      if drift_check?, do: Ravner.Domains.DriftDetector.detect_metadata_drift(prev_meta, saved)

      {:ok, saved}
    else
      {:error, changeset}
    end
  end

  @doc """
  Recalculates cyber risk posture and executive grade for a domain by aggregating
  vulnerabilities, hardcoded secret findings, SSL expiry, headers, and uptime metrics.
  """
  @spec recalculate_risk_score(Domain.t() | integer()) ::
          {:ok, Ravner.Governance.RiskScore.risk_result()} | {:error, term()}
  def recalculate_risk_score(domain_or_id) do
    Ravner.Governance.RiskScore.recalculate_for_domain(domain_or_id)
  end

  # ─── Sync Operations (delegated to SyncCoordinator) ─────────────────────────

  @doc "Replaces all DNS records for a domain with a newly discovered set."
  defdelegate sync_dns_records(domain_id, records), to: SyncCoordinator

  @doc "Replaces all tech evidence for a domain with a newly discovered set."
  defdelegate sync_tech_evidence(domain_id, evidence), to: SyncCoordinator

  @doc "Merges VCS-discovered technologies into a domain's tech evidence."
  defdelegate merge_vcs_tech_evidence(domain_id, technologies, provider \\ "bitbucket"),
    to: SyncCoordinator

  @doc "Collects technologies from all repositories and updates domain tech stack."
  defdelegate sync_all_vcs_tech_evidence_for_domain(domain_id), to: SyncCoordinator

  @doc "Replaces all discovered URLs for a domain with a newly discovered set."
  defdelegate sync_discovered_urls(domain_id, urls), to: SyncCoordinator

  @doc """
  Returns aggregate dashboard statistics.
  """
  @spec dashboard_stats(keyword()) :: map()
  defdelegate dashboard_stats(opts \\ []), to: Ravner.Domains.DashboardStats, as: :get

  @doc "Returns lifecycle states used by the dashboard overview."
  @spec dashboard_lifecycle_states(boolean()) :: [atom()]
  defdelegate dashboard_lifecycle_states(include_under_review? \\ false),
    to: Ravner.Domains.DashboardStats,
    as: :lifecycle_states

  @doc "Returns dashboard lifecycle states eligible for security scanning."
  @spec dashboard_scannable_lifecycle_states(boolean()) :: [atom()]
  defdelegate dashboard_scannable_lifecycle_states(include_under_review? \\ false),
    to: Ravner.Domains.DashboardStats,
    as: :scannable_lifecycle_states

  @doc """
  Converts a list of domains to CSV binary.
  """
  @spec to_csv([Domain.t()]) :: String.t()
  defdelegate to_csv(domains), to: Query

  # ── Internal Helpers ─────────────────────────────────────────────────────────

  defp normalize_atom(value) when is_atom(value), do: value
  defp normalize_atom(value) when is_binary(value), do: String.to_existing_atom(value)

  @doc false
  # A domain in a project belongs to that project's company, however it was assigned.
  def follow_project(changeset) do
    with {:ok, id} when not is_nil(id) <- Ash.Changeset.fetch_change(changeset, :project_id),
         true <- Repo.exists?(where(Ravner.Inventory.Project, id: ^id)) do
      Ash.Changeset.force_change_attributes(changeset, project_assignment_attrs(id))
    else
      _ -> changeset
    end
  end

  defp project_assignment_attrs(nil), do: %{project_id: nil, organization_id: nil, brand_id: nil}

  defp project_assignment_attrs(project_id) do
    project = Repo.get!(Ravner.Inventory.Project, project_id)
    org_id = project.organization_id
    org = if org_id, do: Repo.get!(Ravner.Inventory.Organization, org_id), else: nil

    %{
      project_id: project_id,
      brand_id: org && org.brand_id,
      organization_id: org_id
    }
  end

  defp organization_assignment_attrs(nil), do: %{organization_id: nil, project_id: nil}

  defp organization_assignment_attrs(organization_id) do
    org = Repo.get!(Ravner.Inventory.Organization, organization_id)
    %{organization_id: organization_id, brand_id: org.brand_id, project_id: nil}
  end

  defp bulk_apply(ids, fun) when is_function(fun, 1) do
    ids
    |> list_domains_by_ids()
    |> Enum.reduce_while({:ok, 0}, fn domain, {:ok, count} ->
      case fun.(domain) do
        {:ok, _domain} -> {:cont, {:ok, count + 1}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp execute_ash_action(resource_or_record, action_type, attrs, opts, fallback_changeset) do
    AshRunner.execute(
      resource_or_record,
      action_type,
      attrs,
      opts,
      fallback_changeset,
      "Ravner.Domains"
    )
  end

  defp resolve_metadata_attr(changes, attrs, field) do
    case Map.fetch(changes, field) do
      {:ok, v} ->
        v

      :error ->
        raw =
          case Map.fetch(attrs, field) do
            {:ok, r} -> r
            :error -> Map.get(attrs, to_string(field))
          end

        case raw do
          %DateTime{} = dt -> DateTime.truncate(dt, :second)
          other -> other
        end
    end
  end

  @doc "Lists SSL certificate records for domains in the given lifecycle states."
  @spec list_ssl_certificates([atom()]) :: [map()]
  defdelegate list_ssl_certificates(states), to: Query

  @doc "Lists domain registration / expiration records for domains in the given lifecycle states."
  @spec list_domain_registrations([atom()]) :: [map()]
  defdelegate list_domain_registrations(states), to: Query

  @spec list_renewals(keyword()) :: [Ravner.Domains.Renewals.renewal_item()]
  defdelegate list_renewals(opts \\ []), to: Ravner.Domains.Renewals

  @doc "Returns accessibility compliance counts from the latest completed scan of each domain."
  @spec landing_pulse_counts([atom()], keyword()) :: %{
          a11y_scanned: non_neg_integer(),
          a11y_compliant: non_neg_integer()
        }
  defdelegate landing_pulse_counts(
                lifecycle_states \\ [:priority, :active, :redirect_internal, :redirect_external],
                opts \\ []
              ),
              to: Query
end
