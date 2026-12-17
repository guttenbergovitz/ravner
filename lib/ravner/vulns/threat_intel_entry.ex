defmodule Ravner.Vulns.ThreatIntelEntry do
  @moduledoc "Cached KEV catalogue (raw feed), one row per source."
  use Ecto.Schema
  import Ecto.Changeset

  schema "threat_intel_cache" do
    field :source, :string
    field :payload, :map
    field :fetched_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(entry, attrs) do
    entry
    |> cast(attrs, [:source, :payload, :fetched_at])
    |> validate_required([:source, :payload, :fetched_at])
    |> unique_constraint(:source)
  end
end
