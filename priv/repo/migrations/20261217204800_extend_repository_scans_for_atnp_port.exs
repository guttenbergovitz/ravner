defmodule Ravner.Repo.Migrations.ExtendRepositoryScansForAtnpPort do
  use Ecto.Migration

  def change do
    alter table(:project_repository_vulnerabilities) do
      add :cvss_score, :float
      add :cvss_vector, :string
      add :risk_score, :integer
      add :known_exploited, :boolean, default: false, null: false
      add :kev_status, :string
      add :epss_score, :float
      add :epss_percentile, :float
      add :epss_date, :date
      add :epss_status, :string
      add :sources, {:array, :string}, default: [], null: false
      add :fixed_versions, {:array, :string}, default: [], null: false
      add :dependency_direct, :boolean
      add :dependency_depth, :integer
      add :dependency_type, :string
    end

    create table(:project_repository_scans) do
      add :project_repository_id, references(:project_repositories, on_delete: :delete_all),
        null: false

      add :lock_file, :string
      add :lock_file_hash, :string
      add :input_kind, :string
      add :completeness, :string, null: false, default: "unknown"
      add :resolution, :map, default: %{}, null: false
      add :coverage, :map, default: %{}, null: false
      add :threat_intel, :map, default: %{}, null: false
      add :totals, :map, default: %{}, null: false
      add :policy_decision, :string
      add :scanned_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:project_repository_scans, [:project_repository_id, :scanned_at])

    create table(:project_repository_dependencies) do
      add :scan_id, references(:project_repository_scans, on_delete: :delete_all), null: false

      add :project_repository_id, references(:project_repositories, on_delete: :delete_all),
        null: false

      add :name, :string, null: false
      add :version, :string, null: false
      add :ecosystem, :string, null: false
      add :dependency_type, :string
      add :direct, :boolean, null: false, default: false
      add :depth, :integer
      add :depends_on, {:array, :string}, default: [], null: false
      add :parents, {:array, :string}, default: [], null: false
      add :ambiguous, :boolean, default: false, null: false
      add :scan_status, :string, null: false, default: "scanned"
      add :scan_error, :text
      add :manifest_file, :string

      timestamps(type: :utc_datetime)
    end

    create index(:project_repository_dependencies, [:scan_id])
    create index(:project_repository_dependencies, [:project_repository_id, :name, :version])
  end
end
