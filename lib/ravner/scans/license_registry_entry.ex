defmodule Ravner.Scans.LicenseRegistryEntry do
  @moduledoc "Cached licence for one package version, as the registry reported it."

  use Ecto.Schema
  import Ecto.Changeset

  schema "license_registry_cache" do
    field :ecosystem, :string
    field :package, :string
    field :version, :string
    field :license, :string
    field :queried_at, :utc_datetime_usec
    field :expires_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(entry, attrs) do
    entry
    |> cast(attrs, [:ecosystem, :package, :version, :license, :queried_at, :expires_at])
    |> validate_required([:ecosystem, :package, :version, :queried_at, :expires_at])
    |> unique_constraint([:ecosystem, :package, :version])
  end
end
