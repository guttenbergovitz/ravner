defmodule Ravner.Repo.Migrations.CreateApplicationDependencies do
  use Ecto.Migration

  def change do
    create table(:application_dependencies) do
      add :source_application_id, references(:applications, on_delete: :delete_all), null: false
      add :target_application_id, references(:applications, on_delete: :delete_all), null: false
      add :dependency_type, :string, default: "api", null: false
      add :notes, :string

      timestamps(type: :utc_datetime)
    end

    create index(:application_dependencies, [:source_application_id])
    create index(:application_dependencies, [:target_application_id])

    create unique_index(
             :application_dependencies,
             [:source_application_id, :target_application_id, :dependency_type],
             name: :application_dependencies_unique_edge_index
           )

    create constraint(:application_dependencies, :no_self_dependency,
             check: "source_application_id <> target_application_id"
           )
  end
end
