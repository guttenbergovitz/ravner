defmodule Ravner.Repo.Migrations.CreateFindingHistory do
  use Ecto.Migration

  # One row per problem of a domain or a repository. Scans are pruned and repository rows
  # are replaced, so this is the only record of when a problem appeared and disappeared.
  def change do
    create table(:finding_history) do
      add :domain_id, references(:domains, on_delete: :delete_all)
      add :project_repository_id, references(:project_repositories, on_delete: :delete_all)
      add :key, :string, null: false
      add :phase, :string, null: false
      add :severity, :string
      add :title, :text, null: false
      add :first_seen_at, :utc_datetime, null: false
      add :resolved_at, :utc_datetime
      add :reopened_at, :utc_datetime
      add :reopen_count, :integer, null: false, default: 0
    end

    create unique_index(:finding_history, [:domain_id, :key])
    create unique_index(:finding_history, [:project_repository_id, :key])

    create constraint(:finding_history, :finding_history_one_owner,
             check: "num_nonnulls(domain_id, project_repository_id) = 1"
           )
  end
end
