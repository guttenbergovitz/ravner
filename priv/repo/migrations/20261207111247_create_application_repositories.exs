defmodule Ravner.Repo.Migrations.CreateApplicationRepositories do
  use Ecto.Migration

  def up do
    create table(:application_repositories, primary_key: false) do
      add :application_id, references(:applications, on_delete: :delete_all),
        primary_key: true,
        null: false

      add :project_repository_id, references(:project_repositories, on_delete: :delete_all),
        primary_key: true,
        null: false

      add :role, :string, default: "primary", null: false

      timestamps(type: :utc_datetime)
    end

    create index(:application_repositories, [:project_repository_id])

    execute("""
    INSERT INTO application_repositories (application_id, project_repository_id, role, inserted_at, updated_at)
    SELECT application_id, id, 'primary', NOW() AT TIME ZONE 'utc', NOW() AT TIME ZONE 'utc'
    FROM project_repositories
    WHERE application_id IS NOT NULL
    ON CONFLICT (application_id, project_repository_id) DO NOTHING
    """)
  end

  def down do
    drop table(:application_repositories)
  end
end
