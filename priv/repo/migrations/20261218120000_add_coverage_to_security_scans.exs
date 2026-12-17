defmodule Ravner.Repo.Migrations.AddCoverageToSecurityScans do
  use Ecto.Migration

  # Coverage is recorded per scan going forward. Existing rows stay NULL: their
  # phases were never recorded, so they are reported as legacy, not as complete.
  def change do
    alter table(:security_scans) do
      add :coverage, :map
      add :reliability, :string
    end
  end
end
