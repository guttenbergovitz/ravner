defmodule Ravner.Repo.Migrations.AddAcknowledgeToDowntimeWindows do
  use Ecto.Migration

  def change do
    alter table(:downtime_windows) do
      add :acknowledged_by_id, references(:users, on_delete: :nilify_all)
      add :acknowledged_at, :utc_datetime
    end

    create index(:downtime_windows, [:acknowledged_by_id])
  end
end
