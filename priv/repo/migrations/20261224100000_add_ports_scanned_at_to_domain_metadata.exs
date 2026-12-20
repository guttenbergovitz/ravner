defmodule Ravner.Repo.Migrations.AddPortsScannedAtToDomainMetadata do
  use Ecto.Migration

  # Port findings are measured only when a port probe ran. Recorded ports alone do not say so.
  def change do
    alter table(:domain_metadata) do
      add :ports_scanned_at, :utc_datetime
    end
  end
end
