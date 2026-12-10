defmodule Ravner.Domains.DriftDetector do
  @moduledoc """
  Pure-Ecto Continuous Drift Detection service comparing previous vs incoming
  domain metadata (`ip_v4`, `hosting_platform`) and newly discovered subdomains
  (Shadow IT) on operational domains (ADR 0022).
  """

  import Ecto.Query

  alias Ravner.Domains.{Domain, DomainMetadata, DriftEvent}
  alias Ravner.Repo

  @doc """
  Compares previous `DomainMetadata` against newly persisted `DomainMetadata` for
  a domain and records `DriftEvent` rows when IPv4 addresses or hosting platform change.
  """
  @spec detect_metadata_drift(DomainMetadata.t() | nil, DomainMetadata.t()) :: [DriftEvent.t()]
  def detect_metadata_drift(nil, _new_meta), do: []

  def detect_metadata_drift(%DomainMetadata{} = prev, %DomainMetadata{} = curr) do
    events = []

    prev_ips = normalize_ips(prev.ip_v4)
    curr_ips = normalize_ips(curr.ip_v4)

    events =
      if prev_ips != [] and curr_ips != [] and prev_ips != curr_ips do
        case record_event(
               curr.domain_id,
               "ip_changed",
               "warning",
               Enum.join(prev_ips, ", "),
               Enum.join(curr_ips, ", ")
             ) do
          {:ok, ev} -> [ev | events]
          _ -> events
        end
      else
        events
      end

    prev_host = normalize_str(prev.hosting_platform)
    curr_host = normalize_str(curr.hosting_platform)

    events =
      if prev_host && curr_host && prev_host != curr_host do
        case record_event(curr.domain_id, "hosting_changed", "high", prev_host, curr_host) do
          {:ok, ev} -> [ev | events]
          _ -> events
        end
      else
        events
      end

    Enum.reverse(events)
  end

  @doc """
  Records a `new_subdomain` Shadow-IT drift event for a newly discovered subdomain.
  """
  @spec record_new_subdomain(integer(), String.t()) :: {:ok, DriftEvent.t()} | {:error, term()}
  def record_new_subdomain(domain_id, subdomain_name) do
    record_event(domain_id, "new_subdomain", "info", nil, subdomain_name)
  end

  @doc """
  Lists recent unacknowledged drift events with preloaded `:domain`.
  """
  @spec list_unacknowledged(pos_integer(), keyword()) :: [DriftEvent.t()]
  def list_unacknowledged(limit \\ 10, opts \\ []) do
    lifecycle_states = Keyword.get(opts, :lifecycle_states)
    domain_ids = Keyword.get(opts, :domain_ids)

    query =
      from(e in DriftEvent,
        join: d in Domain,
        on: e.domain_id == d.id,
        where: is_nil(e.acknowledged_at),
        order_by: [desc: e.inserted_at],
        limit: ^limit,
        preload: [:domain]
      )

    query =
      if lifecycle_states do
        where(query, [_e, d], d.lifecycle_state in ^lifecycle_states)
      else
        query
      end

    query =
      if is_list(domain_ids) do
        where(query, [_e, d], d.id in ^domain_ids)
      else
        query
      end

    Repo.all(query)
  end

  @doc """
  Marks a drift event as acknowledged by the given user ID.
  """
  @spec acknowledge(integer() | String.t(), integer()) :: {:ok, DriftEvent.t()} | {:error, term()}
  def acknowledge(id, user_id) do
    case Repo.get(DriftEvent, id) do
      nil ->
        {:error, :not_found}

      event ->
        event
        |> DriftEvent.changeset(%{
          acknowledged_at: DateTime.utc_now() |> DateTime.truncate(:second),
          acknowledged_by_id: user_id
        })
        |> Repo.update()
    end
  end

  defp record_event(domain_id, drift_type, severity, prev_val, new_val) do
    %DriftEvent{}
    |> DriftEvent.changeset(%{
      domain_id: domain_id,
      drift_type: drift_type,
      severity: severity,
      previous_value: prev_val,
      new_value: new_val
    })
    |> Repo.insert()
  end

  defp normalize_ips(ips) when is_list(ips) do
    ips
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.sort()
    |> Enum.uniq()
  end

  defp normalize_ips(_), do: []

  defp normalize_str(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: trimmed
  end

  defp normalize_str(_), do: nil
end
