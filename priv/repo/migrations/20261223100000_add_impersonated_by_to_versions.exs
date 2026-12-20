defmodule Ravner.Repo.Migrations.AddImpersonatedByToVersions do
  use Ecto.Migration

  # Records the administrator who masqueraded as the actor when a version was written.
  def change do
    alter table(:api_tokens_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:applications_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:architecture_constraints_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:brands_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:business_capabilities_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:datastores_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:domains_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:external_services_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:hosting_environments_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:infrastructure_nodes_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:network_accesses_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:notification_rules_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:organizations_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:people_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:project_roles_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:projects_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:registrars_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:risk_exceptions_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:user_invites_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:users_versions) do
      add :impersonated_by_id, :bigint
    end

    alter table(:value_streams_versions) do
      add :impersonated_by_id, :bigint
    end
  end
end
