defmodule Ravner.Repo.Migrations.CreateExternalTicketsAndDomainDriftEvents do
  use Ecto.Migration

  def change do
    create table(:external_tickets) do
      add :target_type, :string, null: false
      add :target_id, :bigint, null: false
      add :finding_ref, :string, null: false
      add :provider, :string, null: false
      add :external_key, :string, null: false
      add :external_url, :string, null: false
      add :title, :string, null: false
      add :created_by_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create unique_index(:external_tickets, [:target_type, :target_id, :finding_ref, :provider],
             name: :external_tickets_unique_finding_provider_idx
           )

    create index(:external_tickets, [:target_type, :target_id])

    create table(:domain_drift_events) do
      add :domain_id, references(:domains, on_delete: :delete_all), null: false
      add :drift_type, :string, null: false
      add :severity, :string, default: "warning", null: false
      add :previous_value, :text
      add :new_value, :text
      add :acknowledged_at, :utc_datetime
      add :acknowledged_by_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:domain_drift_events, [:domain_id, :inserted_at])
    create index(:domain_drift_events, [:acknowledged_at])
  end
end
