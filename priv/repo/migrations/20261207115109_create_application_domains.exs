defmodule Ravner.Repo.Migrations.CreateApplicationDomains do
  use Ecto.Migration

  def up do
    create table(:application_domains) do
      add :application_id, references(:applications, on_delete: :delete_all), null: false
      add :domain_id, references(:domains, on_delete: :delete_all), null: false
      add :mount_path, :string, default: "/", null: false
      add :role, :string, default: "primary", null: false

      timestamps(type: :utc_datetime)
    end

    create index(:application_domains, [:domain_id])
    create index(:application_domains, [:application_id])

    create unique_index(:application_domains, [:application_id, :domain_id, :mount_path],
             name: :application_domains_unique_mount_index
           )

    execute("""
    INSERT INTO application_domains (application_id, domain_id, mount_path, role, inserted_at, updated_at)
    SELECT application_id, id, '/', 'primary', NOW() AT TIME ZONE 'utc', NOW() AT TIME ZONE 'utc'
    FROM domains
    WHERE application_id IS NOT NULL
    ON CONFLICT (application_id, domain_id, mount_path) DO NOTHING
    """)
  end

  def down do
    drop table(:application_domains)
  end
end
