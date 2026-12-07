defmodule Ravner.Governance.AshRunner do
  @moduledoc """
  Shared Ash execution helper for governance contexts (`Ravner.Domains`,
  `Ravner.Inventory`, `Ravner.Accounts`).

  Centralizes:
  - `system_actor/0` for internal context reads/loads where no interactive actor
    is supplied, avoiding scattered `authorize?: false` policy bypasses.
  - `auth_opts/1` to resolve `[actor: actor || system_actor()]`.
  - `execute/6` to run `:create`, `:update`, named update actions, and `:destroy`
    with consistent `:forbidden` mapping and `AshErrorHelpers.to_ecto_changeset/2`
    fallback behavior.
  """

  require Ash.Query
  require Logger

  @type actor :: map() | nil

  @doc """
  Returns the canonical system actor map used for internal governance reads
  and background operations that have no interactive user actor.
  """
  @spec system_actor() :: %{role: :admin}
  def system_actor, do: %{role: :admin}

  @doc """
  Builds Ash authorization options, defaulting to `system_actor/0` when
  no explicit actor is provided.
  """
  @spec auth_opts(actor() | keyword()) :: [actor: map()]
  def auth_opts(opts \\ [])

  def auth_opts(opts) when is_list(opts) do
    [actor: Keyword.get(opts, :actor) || system_actor()]
  end

  def auth_opts(nil), do: [actor: system_actor()]
  def auth_opts(actor) when is_map(actor), do: [actor: actor]

  @doc """
  Lists `AshPaperTrail` versions for `version_resource` matching `source_id`,
  ordered newest-first. Returns `[]` on query/authorization errors.

  Pass `load: [relationship, ...]` to preload relationships on every version,
  for example the `:actor` recorded by `Ravner.Governance.VersionActor`.
  """
  @spec list_versions(module(), integer(), keyword()) :: [map()]
  def list_versions(version_resource, source_id, opts \\ []) when is_integer(source_id) do
    version_resource
    |> Ash.Query.filter(version_source_id == ^source_id)
    |> Ash.Query.sort(version_inserted_at: :desc)
    |> Ash.read!(auth_opts())
    |> load_versions(Keyword.get(opts, :load, []))
  rescue
    _e in [
      Ash.Error.Invalid,
      Ash.Error.Forbidden,
      Ash.Error.Unknown,
      Postgrex.Error,
      Ecto.QueryError
    ] ->
      []
  end

  defp load_versions(versions, []), do: versions
  defp load_versions(versions, load), do: Ash.load!(versions, load, auth_opts())

  @doc """
  Executes an Ash write action (`:create`, `:update`, named update action, or `:destroy`)
  against a pre-validated fallback Ecto changeset, returning `{:ok, record}`,
  `{:error, :forbidden}`, or `{:error, changeset}`.
  """
  @spec execute(module() | struct(), atom(), map(), keyword(), Ecto.Changeset.t(), String.t()) ::
          {:ok, struct()} | {:error, :forbidden | Ecto.Changeset.t()}
  def execute(
        resource_or_record,
        action_type,
        attrs,
        opts,
        fallback_changeset,
        context_label \\ "Ravner.Governance"
      ) do
    actor = Keyword.get(opts, :actor)

    if fallback_changeset.valid? do
      resource_or_record
      |> run_action(action_type, attrs, actor)
      |> normalize_result(resource_or_record, action_type, fallback_changeset, context_label)
    else
      {:error, fallback_changeset}
    end
  end

  defp run_action(resource, :create, attrs, actor) do
    resource
    |> Ash.Changeset.for_create(:create, attrs, actor: actor)
    |> Ash.create()
  end

  defp run_action(record, :destroy, _attrs, actor) do
    Ash.destroy(record, actor: actor)
  end

  defp run_action(record, action, attrs, actor) when is_atom(action) do
    record
    |> Ash.Changeset.for_update(action, attrs, actor: actor)
    |> Ash.update()
  end

  defp normalize_result(:ok, record, _action, _fallback, _label), do: {:ok, record}
  defp normalize_result({:ok, record}, _orig, _action, _fallback, _label), do: {:ok, record}

  defp normalize_result(
         {:error, %Ash.Error.Invalid{errors: [%Ash.Error.Forbidden{} | _]}},
         _orig,
         _action,
         _fallback,
         _label
       ),
       do: {:error, :forbidden}

  defp normalize_result({:error, %Ash.Error.Forbidden{}}, _orig, _action, _fallback, _label),
    do: {:error, :forbidden}

  defp normalize_result({:error, ash_err}, _orig, action_type, fallback_changeset, context_label) do
    Logger.warning(
      "#{context_label}: Ash #{action_type} action failed, falling back to changeset: " <>
        inspect(ash_err, limit: :infinity, printable_limit: 4096)
    )

    {:error, Ravner.AshErrorHelpers.to_ecto_changeset(ash_err, fallback_changeset)}
  end
end
