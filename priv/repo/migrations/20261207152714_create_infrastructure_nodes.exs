defmodule Ravner.Repo.Migrations.CreateInfrastructureNodes do
  use Ecto.Migration

  def change do
    create table(:infrastructure_nodes) do
      add :name, :string, null: false
      add :slug, :string, null: false
      add :node_type, :string, default: "load_balancer", null: false
      add :role, :string, default: "ingress", null: false
      add :provider, :string
      add :endpoint, :string
      add :notes, :text
      add :application_id, references(:applications, on_delete: :delete_all), null: false
      add :hosting_environment_id, references(:hosting_environments, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create unique_index(:infrastructure_nodes, [:slug])
    create index(:infrastructure_nodes, [:application_id])
    create index(:infrastructure_nodes, [:hosting_environment_id])
    create index(:infrastructure_nodes, [:node_type])

    create table(:infrastructure_nodes_versions, primary_key: false) do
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

    create index(:infrastructure_nodes_versions, [:version_source_id])
    create index(:infrastructure_nodes_versions, [:actor_id])
  end
end
