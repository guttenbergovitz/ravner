defmodule Ravner.Repo.Migrations.AddSecretsScanCompleteToProjectRepositories do
  use Ecto.Migration

  # Whether the last secrets scan read every candidate file. A scan that could not fetch
  # some files measured only part of the repository, so it must not count as a full pass.
  def change do
    alter table(:project_repositories) do
      add :secrets_scan_complete, :boolean, default: false, null: false
    end
  end
end
