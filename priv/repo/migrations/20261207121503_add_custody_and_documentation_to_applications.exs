defmodule Ravner.Repo.Migrations.AddCustodyAndDocumentationToApplications do
  use Ecto.Migration

  def change do
    alter table(:applications) do
      add :code_custody, :string, default: "internal", null: false
      add :custody_notes, :string
      add :documentation_status, :string, default: "undocumented", null: false
    end

    create table(:application_documentation_links) do
      add :application_id, references(:applications, on_delete: :delete_all), null: false
      add :title, :string, null: false
      add :url, :string, null: false
      add :kind, :string, default: "confluence", null: false

      timestamps(type: :utc_datetime)
    end

    create index(:application_documentation_links, [:application_id])
  end
end
