defmodule Ravner.Repo.Migrations.AddKevDueDateToRepositoryVulnerabilities do
  use Ecto.Migration

  # CISA's remediation deadline for a KEV-listed CVE. NULL for rows recorded before
  # this column existed, and for findings not in KEV.
  def change do
    alter table(:project_repository_vulnerabilities) do
      add :kev_due_date, :date
    end
  end
end
