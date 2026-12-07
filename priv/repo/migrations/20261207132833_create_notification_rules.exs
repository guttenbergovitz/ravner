defmodule Ravner.Repo.Migrations.CreateNotificationRules do
  use Ecto.Migration

  def change do
    create table(:notification_rules) do
      add :event_type, :string, null: false
      add :label, :string, null: false
      add :description, :string
      add :enabled, :boolean, default: true, null: false
      add :notify_functional_owners, :boolean, default: true, null: false
      add :notify_business_owners, :boolean, default: false, null: false
      add :notify_security_admins, :boolean, default: false, null: false
      add :channels, {:array, :string}, default: ["email"], null: false
      add :cooldown_minutes, :integer, default: 60, null: false
      add :business_escalation_minutes, :integer, default: 0, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:notification_rules, [:event_type])

    create table(:notification_rules_versions, primary_key: false) do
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

    create index(:notification_rules_versions, [:version_source_id])
    create index(:notification_rules_versions, [:actor_id])
  end
end
