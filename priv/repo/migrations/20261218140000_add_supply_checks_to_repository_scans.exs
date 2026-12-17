defmodule Ravner.Repo.Migrations.AddSupplyChecksToRepositoryScans do
  use Ecto.Migration

  # Licence and IaC results per scan, each with its own coverage and gaps.
  # Existing scans stay empty: no check was run for them.
  def change do
    alter table(:project_repository_scans) do
      add :supply_checks, :map, default: %{}, null: false
    end
  end
end
