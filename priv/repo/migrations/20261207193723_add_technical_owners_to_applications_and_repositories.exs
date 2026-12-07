defmodule Ravner.Repo.Migrations.AddTechnicalOwnersToApplicationsAndRepositories do
  use Ecto.Migration

  def change do
    alter table(:applications) do
      add :technical_owner_id, references(:people, on_delete: :nilify_all)
      add :backup_contact_id, references(:people, on_delete: :nilify_all)
    end

    create index(:applications, [:technical_owner_id])
    create index(:applications, [:backup_contact_id])

    alter table(:project_repositories) do
      add :technical_owner_id, references(:people, on_delete: :nilify_all)
    end

    create index(:project_repositories, [:technical_owner_id])
  end
end
