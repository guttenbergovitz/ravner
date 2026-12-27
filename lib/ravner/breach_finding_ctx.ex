defmodule Ravner.BreachFindingCtx do
  @moduledoc """
  Public API for managing breach findings.
  Handles upsert (insert or update) while preserving existing status.
  Provides status changes with audit logging.
  """

  import Ecto.Query, only: [from: 2]

  alias Ravner.{Repo, BreachFinding}

  @spec list_findings() :: [BreachFinding.t()]
  def list_findings do
    from(f in BreachFinding, order_by: [desc: f.inserted_at])
    |> Repo.all()
  end

  @doc """
  True when more accounts leaked than any earlier lookup of the domain found. Titles carry
  the age of the leak and change on their own, so they do not tell.
  """
  @spec grown?(String.t(), map()) :: boolean()
  def grown?(domain, detail) do
    field =
      if Map.has_key?(detail, "employees_count"), do: "employees_count", else: "users_count"

    from(f in BreachFinding, where: f.domain == ^domain, select: f.detail)
    |> Repo.all()
    |> Enum.all?(&((&1[field] || 0) < (detail[field] || 0)))
  end

  @spec upsert_finding(map()) :: {:ok, BreachFinding.t()} | {:error, Ecto.Changeset.t()}
  def upsert_finding(attrs) do
    %BreachFinding{}
    |> BreachFinding.changeset(attrs)
    |> Repo.insert(
      on_conflict:
        {:replace,
         [
           :severity,
           :detail,
           :updated_at,
           :external_id,
           :source
           # status intentionally excluded to preserve existing value
         ]},
      conflict_target: [:domain, :title, :source],
      returning: true
    )
  end

  @spec set_status(integer(), String.t()) :: {:ok, BreachFinding.t()} | {:error, term()}
  def set_status(id, new_status) when new_status in ~w[new resolved false_positive ignored] do
    case Repo.get(BreachFinding, id) do
      nil ->
        {:error, :not_found}

      finding ->
        finding
        |> BreachFinding.changeset(%{status: new_status})
        |> Repo.update()
        |> case do
          {:ok, updated} ->
            Ravner.ActivityLog.emit(:done, "Breach finding ##{id} marked as #{new_status}")
            {:ok, updated}

          error ->
            error
        end
    end
  end
end
