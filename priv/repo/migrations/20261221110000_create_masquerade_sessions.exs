defmodule Ravner.Repo.Migrations.CreateMasqueradeSessions do
  use Ecto.Migration

  # Audit trail for administrator masquerade: one row per start, closed on stop.
  def change do
    create table(:masquerade_sessions) do
      add :admin_user_id, references(:users, on_delete: :restrict), null: false
      add :target_user_id, references(:users, on_delete: :restrict), null: false
      add :started_at, :utc_datetime, null: false
      add :ended_at, :utc_datetime
      add :ip_address, :string

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:masquerade_sessions, [:admin_user_id, :ended_at])
  end
end
