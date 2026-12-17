defmodule Ravner.Repo.Migrations.CreateThreatIntelCache do
  use Ecto.Migration

  # KEV catalogue kept as the raw feed, so it is parsed the same way whether it came
  # from the network or from here. EPSS is kept per CVE, because a scan asks for a
  # handful of ids, not the whole catalogue.
  def change do
    create table(:threat_intel_cache) do
      add :source, :string, null: false
      add :payload, :map, null: false
      add :fetched_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:threat_intel_cache, [:source])

    create table(:epss_cache) do
      add :cve_id, :string, null: false
      add :epss, :float, null: false
      add :percentile, :float, null: false
      add :score_date, :string
      add :fetched_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:epss_cache, [:cve_id])
  end
end
