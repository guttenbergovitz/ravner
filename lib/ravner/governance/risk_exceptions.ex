defmodule Ravner.Governance.RiskExceptions do
  @moduledoc """
  Context facade for time-bounded `Ravner.Governance.RiskException` compliance records (ADR 0021).
  """

  require Ash.Query
  import Ecto.Query

  alias Ravner.Governance.{AshRunner, RiskException}
  alias Ravner.Repo

  @spec list_risk_exceptions(keyword()) :: [RiskException.t()]
  def list_risk_exceptions(opts \\ []) do
    status = Keyword.get(opts, :status)

    RiskException
    |> Ash.Query.sort(expires_at: :asc)
    |> then(fn q ->
      if status && status != "all", do: Ash.Query.filter(q, status == ^to_string(status)), else: q
    end)
    |> Ash.read!(AshRunner.auth_opts(opts))
    |> Ash.load!([:owner_person], AshRunner.auth_opts(opts))
  end

  @spec list_active_risk_exceptions() :: [RiskException.t()]
  def list_active_risk_exceptions do
    list_risk_exceptions(status: "active")
  end

  @spec get_risk_exception!(integer() | String.t()) :: RiskException.t()
  def get_risk_exception!(id) do
    RiskException
    |> Ash.get!(id, AshRunner.auth_opts())
    |> Ash.load!([:owner_person], AshRunner.auth_opts())
  end

  @spec create_risk_exception(map(), keyword()) ::
          {:ok, RiskException.t()} | {:error, term()}
  def create_risk_exception(attrs, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    attrs =
      if actor && is_nil(Map.get(attrs, :approved_by_id) || Map.get(attrs, "approved_by_id")) do
        Map.put(attrs, :approved_by_id, actor.id)
      else
        attrs
      end

    RiskException
    |> Ash.Changeset.for_create(:create, attrs, AshRunner.auth_opts(opts))
    |> Ash.create()
  end

  @spec revoke_risk_exception(RiskException.t(), String.t() | nil, keyword()) ::
          {:ok, RiskException.t()} | {:error, term()}
  def revoke_risk_exception(%RiskException{} = exception, reason \\ nil, opts \\ []) do
    exception
    |> Ash.Changeset.for_update(:revoke, %{revocation_reason: reason}, AshRunner.auth_opts(opts))
    |> Ash.update()
  end

  @spec renew_risk_exception(RiskException.t(), DateTime.t(), String.t() | nil, keyword()) ::
          {:ok, RiskException.t()} | {:error, term()}
  def renew_risk_exception(
        %RiskException{} = exception,
        expires_at,
        justification \\ nil,
        opts \\ []
      ) do
    attrs =
      %{expires_at: expires_at}
      |> then(fn m ->
        if justification && String.trim(justification) != "",
          do: Map.put(m, :justification, justification),
          else: m
      end)

    exception
    |> Ash.Changeset.for_update(:renew, attrs, AshRunner.auth_opts(opts))
    |> Ash.update()
  end

  @doc """
  Marks active risk exceptions whose `expires_at` is in the past as `"expired"`.
  Returns the number of expired records.
  """
  @spec expire_overdue_exceptions(DateTime.t()) :: non_neg_integer()
  def expire_overdue_exceptions(now \\ DateTime.utc_now()) do
    {count, _} =
      from(r in RiskException, where: r.status == "active" and r.expires_at < ^now)
      |> Repo.update_all(set: [status: "expired", updated_at: now])

    count
  end
end
