defmodule Ravner.Integrations.ExternalTicket do
  @moduledoc """
  Pure-Ecto record linking a Ravner finding or readiness gap to an external
  Jira or GitHub Issues ticket to prevent duplicate ticket creation (ADR 0022).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "external_tickets" do
    field :target_type, :string
    field :target_id, :integer
    field :finding_ref, :string
    field :provider, :string
    field :external_key, :string
    field :external_url, :string
    field :title, :string
    field :created_by_id, :integer

    timestamps(type: :utc_datetime)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(ticket, attrs) do
    ticket
    |> cast(attrs, [
      :target_type,
      :target_id,
      :finding_ref,
      :provider,
      :external_key,
      :external_url,
      :title,
      :created_by_id
    ])
    |> validate_required([
      :target_type,
      :target_id,
      :finding_ref,
      :provider,
      :external_key,
      :external_url,
      :title
    ])
    |> validate_inclusion(:provider, ~w(jira github))
    |> unique_constraint([:target_type, :target_id, :finding_ref, :provider],
      name: :external_tickets_unique_finding_provider_idx
    )
  end
end
