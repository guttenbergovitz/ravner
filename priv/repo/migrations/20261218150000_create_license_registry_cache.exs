defmodule Ravner.Repo.Migrations.CreateLicenseRegistryCache do
  use Ecto.Migration

  # Licences fetched from package registries. A nil licence is cached too: the
  # registry answered, and asking again would not change the answer until expiry.
  def change do
    create table(:license_registry_cache) do
      add :ecosystem, :string, null: false
      add :package, :string, null: false
      add :version, :string, null: false
      add :license, :string
      add :queried_at, :utc_datetime_usec, null: false
      add :expires_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:license_registry_cache, [:ecosystem, :package, :version])
  end
end
