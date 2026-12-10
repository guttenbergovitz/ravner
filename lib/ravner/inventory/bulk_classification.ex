defmodule Ravner.Inventory.BulkClassification do
  @moduledoc """
  Governance-audited bulk classification and ownership assignment operations
  for Projects, Applications, and Repositories, plus aggregate orphan triage counts.

  Every write routes through the corresponding Ash resource with `:actor` propagation
  so `Ash.Policy.Authorizer` and `AshPaperTrail` + `VersionActor` stay enforced.
  """

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.Inventory

  alias Ravner.Inventory.{
    Application,
    ApplicationRepository,
    Project,
    ProjectRepository
  }

  alias Ravner.Repo

  @project_fields [:project_manager_id, :product_owner_id, :organization_id]
  @app_fields [:project_id, :criticality, :code_custody, :documentation_status]

  @type triage_summary :: %{
          unassigned_domains: non_neg_integer(),
          projects_missing_owners: non_neg_integer(),
          unclassified_applications: non_neg_integer(),
          unassigned_repositories: non_neg_integer(),
          total: non_neg_integer()
        }

  @doc """
  Returns aggregate counts of unclassified / orphan assets across all 4 asset classes.
  """
  @spec triage_summary(keyword()) :: triage_summary()
  def triage_summary(opts \\ []) do
    lifecycle_states = Keyword.get(opts, :lifecycle_states)
    application_lifecycle_states = Keyword.get(opts, :application_lifecycle_states)

    unassigned_domains =
      Domain
      |> where([d], is_nil(d.project_id))
      |> maybe_filter_lifecycle_states(lifecycle_states)
      |> Repo.aggregate(:count)

    projects_missing_owners =
      Project
      |> where([p], is_nil(p.project_manager_id) or is_nil(p.product_owner_id))
      |> Repo.aggregate(:count)

    unclassified_applications =
      Application
      |> where([a], is_nil(a.project_id) or a.documentation_status == "undocumented")
      |> maybe_filter_application_lifecycle(application_lifecycle_states)
      |> Repo.aggregate(:count)

    linked_repo_ids =
      ApplicationRepository
      |> select([ar], ar.project_repository_id)
      |> distinct(true)

    unassigned_repositories =
      ProjectRepository
      |> where([r], is_nil(r.project_id) or r.id not in subquery(linked_repo_ids))
      |> Repo.aggregate(:count)

    %{
      unassigned_domains: unassigned_domains,
      projects_missing_owners: projects_missing_owners,
      unclassified_applications: unclassified_applications,
      unassigned_repositories: unassigned_repositories,
      total:
        unassigned_domains + projects_missing_owners + unclassified_applications +
          unassigned_repositories
    }
  end

  defp maybe_filter_lifecycle_states(query, nil), do: query

  defp maybe_filter_lifecycle_states(query, lifecycle_states) do
    where(query, [d], d.lifecycle_state in ^lifecycle_states)
  end

  defp maybe_filter_application_lifecycle(query, nil), do: query

  defp maybe_filter_application_lifecycle(query, lifecycle_states) do
    where(query, [a], a.lifecycle_state in ^lifecycle_states)
  end

  @doc """
  Bulk-assigns `project_manager_id`, `product_owner_id`, and/or `organization_id`
  across multiple Projects via Ash with actor attribution.
  """
  @spec bulk_assign_projects([integer()], map(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, :forbidden | :no_changes | term()}
  def bulk_assign_projects(ids, attrs, opts \\ []) when is_list(ids) and is_map(attrs) do
    clean_attrs = pick_present_attrs(attrs, @project_fields)

    if map_size(clean_attrs) == 0 do
      {:error, :no_changes}
    else
      apply_bulk(ids, fn id ->
        case Repo.get(Project, id) do
          nil -> :skip
          project -> Inventory.update_project(project, clean_attrs, opts)
        end
      end)
    end
  end

  @doc """
  Bulk-classifies `project_id`, `criticality`, `code_custody`, and/or `documentation_status`
  across multiple Applications via Ash with actor attribution.
  """
  @spec bulk_classify_applications([integer()], map(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, :forbidden | :no_changes | term()}
  def bulk_classify_applications(ids, attrs, opts \\ []) when is_list(ids) and is_map(attrs) do
    clean_attrs = pick_present_attrs(attrs, @app_fields)

    if map_size(clean_attrs) == 0 do
      {:error, :no_changes}
    else
      apply_bulk(ids, fn id ->
        case Repo.get(Application, id) do
          nil -> :skip
          app -> Inventory.update_application(app, clean_attrs, opts)
        end
      end)
    end
  end

  @doc """
  Bulk-assigns `project_id` and/or links an `application_id` (via `application_repositories`)
  across multiple Repositories via Ash with actor attribution.
  """
  @spec bulk_assign_repositories([integer()], map(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, :forbidden | :no_changes | term()}
  def bulk_assign_repositories(ids, attrs, opts \\ []) when is_list(ids) and is_map(attrs) do
    project_id = fetch_present(attrs, :project_id)
    app_id = fetch_present(attrs, :application_id)
    role = fetch_present(attrs, :role) || "primary"

    if is_nil(project_id) and is_nil(app_id) do
      {:error, :no_changes}
    else
      apply_bulk(ids, fn id ->
        assign_single_repository(id, project_id, app_id, role, opts)
      end)
    end
  end

  defp assign_single_repository(repo_id, project_id, app_id, role, opts) do
    case Repo.get(ProjectRepository, repo_id) do
      nil ->
        :skip

      repo ->
        with {:ok, _} <- maybe_update_repo_project(repo, project_id, opts),
             {:ok, _} <- maybe_link_repo_app(repo.id, app_id, role, opts) do
          {:ok, repo}
        end
    end
  end

  defp maybe_update_repo_project(repo, nil, _opts), do: {:ok, repo}

  defp maybe_update_repo_project(repo, project_id, opts) do
    Inventory.update_project_repository(repo, %{project_id: project_id}, opts)
  end

  defp maybe_link_repo_app(_repo_id, nil, _role, _opts), do: {:ok, :skipped}

  defp maybe_link_repo_app(repo_id, app_id, role, opts) do
    link_opts = Keyword.put(opts, :role, role)

    case Inventory.link_application_repository(app_id, repo_id, link_opts) do
      {:ok, link} -> {:ok, link}
      {:error, :forbidden} = err -> err
      # Already linked to this application is treated as idempotent success
      {:error, _changeset} -> {:ok, :already_linked}
    end
  end

  defp apply_bulk(ids, fun) do
    ids
    |> Enum.uniq()
    |> Enum.reduce_while({:ok, 0}, fn id, {:ok, count} ->
      case fun.(id) do
        {:ok, _} -> {:cont, {:ok, count + 1}}
        :skip -> {:cont, {:ok, count}}
        {:error, :forbidden} -> {:halt, {:error, :forbidden}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp pick_present_attrs(attrs, allowed_keys) do
    Enum.reduce(allowed_keys, %{}, fn key, acc ->
      case fetch_present(attrs, key) do
        nil -> acc
        val -> Map.put(acc, key, val)
      end
    end)
  end

  defp fetch_present(attrs, key) do
    val = Map.get(attrs, key) || Map.get(attrs, Atom.to_string(key))

    case val do
      nil -> nil
      "" -> nil
      v -> v
    end
  end
end
