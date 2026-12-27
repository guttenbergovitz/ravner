defmodule Ravner.Notifications.DeliveryLogs do
  @moduledoc """
  Pure Ecto persistence and cooldown query helpers for `notification_delivery_logs`.
  """

  import Ecto.Query

  alias Ravner.Notifications.DeliveryLog
  alias Ravner.Repo

  @doc """
  Inserts a notification delivery log entry.
  """
  @spec record(map()) :: {:ok, DeliveryLog.t()} | {:error, Ecto.Changeset.t()}
  def record(attrs) when is_map(attrs) do
    %DeliveryLog{}
    |> DeliveryLog.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Returns true when a matching `{event_type, dedup_key}` notification was already
  queued or sent within the last `cooldown_minutes`.
  """
  @spec in_cooldown?(String.t(), String.t() | nil, non_neg_integer()) :: boolean()
  def in_cooldown?(_event_type, nil, _cooldown_minutes), do: false
  def in_cooldown?(_event_type, "", _cooldown_minutes), do: false

  def in_cooldown?(_event_type, _dedup_key, cooldown)
      when not is_integer(cooldown) or cooldown <= 0, do: false

  def in_cooldown?(event_type, dedup_key, cooldown_minutes)
      when is_binary(event_type) and is_binary(dedup_key) do
    cutoff = DateTime.add(DateTime.utc_now(), -cooldown_minutes * 60, :second)

    DeliveryLog
    |> where(
      [l],
      l.event_type == ^event_type and
        l.dedup_key == ^dedup_key and
        l.status in ["queued", "sent"] and
        l.inserted_at >= ^cutoff
    )
    |> Repo.exists?()
  end

  @doc "The newest log entry whose fields equal the given values."
  @spec last(keyword()) :: DeliveryLog.t() | nil
  def last(fields) do
    DeliveryLog |> where(^fields) |> order_by(desc: :id) |> limit(1) |> Repo.one()
  end

  @doc """
  Lists recent notification delivery logs, newest first.

  Supported options:
  - `:channel` — filter by channel string (e.g. `"email"`, `"slack"`, `"telegram"`)
  - `:status` — filter by status (`"queued"`, `"sent"`, `"failed"`, `"skipped"`)
  - `:event_type` — filter by event type
  - `:limit` — max rows to return (default `50`)
  """
  @spec list_logs(keyword()) :: [DeliveryLog.t()]
  def list_logs(opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)

    DeliveryLog
    |> maybe_filter(:channel, Keyword.get(opts, :channel))
    |> maybe_filter(:status, Keyword.get(opts, :status))
    |> maybe_filter(:event_type, Keyword.get(opts, :event_type))
    |> order_by([l], desc: l.inserted_at, desc: l.id)
    |> limit(^limit)
    |> Repo.all()
  end

  defp maybe_filter(query, _field, nil), do: query
  defp maybe_filter(query, _field, ""), do: query
  defp maybe_filter(query, _field, "all"), do: query

  defp maybe_filter(query, :channel, val), do: where(query, [l], l.channel == ^val)
  defp maybe_filter(query, :status, val), do: where(query, [l], l.status == ^val)
  defp maybe_filter(query, :event_type, val), do: where(query, [l], l.event_type == ^val)
end
