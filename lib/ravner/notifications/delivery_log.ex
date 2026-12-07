defmodule Ravner.Notifications.DeliveryLog do
  @moduledoc """
  Ecto schema recording outbound notification delivery attempts across
  Email, Slack, Microsoft Teams, Discord, Telegram, and SMS.

  Kept on pure Ecto (outside Ash) per Ravner's Stop Line for high-volume
  runtime telemetry and cooldown lookups.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @statuses ["queued", "sent", "failed", "skipped"]

  @type t :: %__MODULE__{}

  schema "notification_delivery_logs" do
    field :event_type, :string
    field :channel, :string
    field :stage, :string, default: "initial"
    field :status, :string
    field :recipient_summary, :string
    field :dedup_key, :string
    field :error_message, :string
    field :domain_id, :integer
    field :project_id, :integer
    field :sent_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(log, attrs) do
    log
    |> cast(attrs, [
      :event_type,
      :channel,
      :stage,
      :status,
      :recipient_summary,
      :dedup_key,
      :error_message,
      :domain_id,
      :project_id,
      :sent_at
    ])
    |> validate_required([:event_type, :channel, :status])
    |> validate_inclusion(:status, @statuses)
  end
end
