defmodule Ravner.Repo.Migrations.AddSecretsScannedAtToProjectRepositories do
  use Ecto.Migration

  # When the secrets scan last completed for a repository. Kept apart from
  # last_scanned_at (SCA) so an SCA run never implies that secrets were measured.
  def change do
    alter table(:project_repositories) do
      add :secrets_scanned_at, :utc_datetime
    end
  end
end
