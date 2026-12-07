defmodule Ravner.Repo.Migrations.CreateRiskExceptionsAndPortfolioRiskSnapshots do
  use Ecto.Migration

  def change do
    create table(:risk_exceptions) do
      add :target_type, :string, null: false
      add :target_id, :bigint, null: false
      add :finding_ref, :string, null: false
      add :title, :string, null: false
      add :justification, :text, null: false
      add :status, :string, default: "active", null: false
      add :expires_at, :utc_datetime, null: false
      add :revoked_at, :utc_datetime
      add :revocation_reason, :text
      add :approved_by_id, references(:users, on_delete: :nilify_all)
      add :owner_person_id, references(:people, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:risk_exceptions, [:target_type, :target_id])
    create index(:risk_exceptions, [:status, :expires_at])
    create index(:risk_exceptions, [:approved_by_id])
    create index(:risk_exceptions, [:owner_person_id])

    create table(:risk_exceptions_versions, primary_key: false) do
      add :id, :bigserial, null: false, primary_key: true
      add :version_action_type, :text, null: false
      add :version_action_name, :text, null: false
      add :version_source_id, :bigint, null: false
      add :actor_id, :bigint
      add :changes, :map

      add :version_inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :version_updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create index(:risk_exceptions_versions, [:version_source_id])
    create index(:risk_exceptions_versions, [:actor_id])

    create table(:portfolio_risk_snapshots) do
      add :snapshot_date, :date, null: false
      add :total_domains, :integer, default: 0, null: false
      add :primary_ssl_expired, :integer, default: 0, null: false
      add :primary_ssl_soon_14d, :integer, default: 0, null: false
      add :critical_findings, :integer, default: 0, null: false
      add :high_findings, :integer, default: 0, null: false
      add :active_secrets, :integer, default: 0, null: false
      add :unclassified_assets, :integer, default: 0, null: false
      add :critical_apps_missing_owner, :integer, default: 0, null: false
      add :active_outages, :integer, default: 0, null: false
      add :composite_risk_score, :integer, default: 0, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:portfolio_risk_snapshots, [:snapshot_date])
  end
end
