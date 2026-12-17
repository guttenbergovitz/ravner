defmodule Ravner.Repo.Migrations.AddRiskCoverageToDomainMetadata do
  use Ecto.Migration

  def change do
    alter table(:domain_metadata) do
      add :risk_coverage, :float
      add :risk_incomplete, :boolean, default: false, null: false
    end

    create index(:domain_metadata, [:risk_incomplete])
  end
end
