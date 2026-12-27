defmodule Ravner.Repo.Migrations.CreateDiscoveryNotes do
  use Ecto.Migration

  # What people told us about a domain: the statement, who it came from and how sure it is.
  def change do
    create table(:discovery_notes) do
      add :domain_id, references(:domains, on_delete: :delete_all), null: false
      add :application_id, references(:applications, on_delete: :nilify_all)
      add :body, :text, null: false
      add :source_name, :string
      add :source_person_id, references(:people, on_delete: :nilify_all)
      add :certainty, :string, null: false, default: "assumed"
      add :recorded_by_id, references(:users, on_delete: :nilify_all)
      add :confirmed_at, :utc_datetime
      add :confirmed_by_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:discovery_notes, [:domain_id])
    create index(:discovery_notes, [:application_id])
  end
end
