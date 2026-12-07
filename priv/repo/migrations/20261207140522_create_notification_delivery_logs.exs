defmodule Ravner.Repo.Migrations.CreateNotificationDeliveryLogs do
  use Ecto.Migration

  def change do
    create table(:notification_delivery_logs) do
      add :event_type, :string, null: false
      add :channel, :string, null: false
      add :stage, :string, default: "initial", null: false
      add :status, :string, null: false
      add :recipient_summary, :string
      add :dedup_key, :string
      add :error_message, :text
      add :domain_id, references(:domains, on_delete: :nilify_all)
      add :project_id, references(:projects, on_delete: :nilify_all)
      add :sent_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index(:notification_delivery_logs, [:event_type, :dedup_key, :inserted_at])
    create index(:notification_delivery_logs, [:channel])
    create index(:notification_delivery_logs, [:status])
    create index(:notification_delivery_logs, [:inserted_at])
  end
end
