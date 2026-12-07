defmodule Ravner.Domains.DriftEvent do
  @moduledoc """
  Pure-Ecto record of unexpected production infrastructure or Shadow-IT drift
  detected during continuous domain scans (ADR 0022).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "domain_drift_events" do
    belongs_to :domain, Ravner.Domains.Domain
    field :drift_type, :string
    field :severity, :string, default: "warning"
    field :previous_value, :string
    field :new_value, :string
    field :acknowledged_at, :utc_datetime
    field :acknowledged_by_id, :integer

    timestamps(type: :utc_datetime)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(event, attrs) do
    event
    |> cast(attrs, [
      :domain_id,
      :drift_type,
      :severity,
      :previous_value,
      :new_value,
      :acknowledged_at,
      :acknowledged_by_id
    ])
    |> validate_required([:domain_id, :drift_type])
    |> validate_inclusion(
      :drift_type,
      ~w(ip_changed hosting_changed new_subdomain headers_degraded)
    )
    |> validate_inclusion(:severity, ~w(info warning high))
  end
end
