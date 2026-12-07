defmodule Ravner.Repo.Migrations.AddActorIdToApplicationVersions do
  use Ecto.Migration

  def change do
    alter table(:applications_versions) do
      # Deliberately without a foreign key: audit history must survive user deletion.
      add :actor_id, :bigint
    end
  end
end
