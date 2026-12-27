defmodule Ravner.Repo.Migrations.AddMaintainerOrganizationToApplications do
  use Ecto.Migration

  # The company that does the work, often an outside contractor. The owning company comes
  # from the project or the domain.
  def change do
    alter table(:applications) do
      add :maintainer_organization_id, references(:organizations, on_delete: :nilify_all)
    end

    create index(:applications, [:maintainer_organization_id])
  end
end
