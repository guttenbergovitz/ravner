defmodule Ravner.Vulns.EpssEntry do
  @moduledoc "Cached EPSS score for one CVE."
  use Ecto.Schema
  import Ecto.Changeset

  schema "epss_cache" do
    field :cve_id, :string
    field :epss, :float
    field :percentile, :float
    field :score_date, :string
    field :fetched_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(entry, attrs) do
    entry
    |> cast(attrs, [:cve_id, :epss, :percentile, :score_date, :fetched_at])
    |> validate_required([:cve_id, :epss, :percentile, :fetched_at])
    |> unique_constraint(:cve_id)
  end
end
