defmodule Ravner.Repo.Migrations.AddActorIdToRemainingGovernanceVersions do
  use Ecto.Migration

  @version_tables [
    :users_versions,
    :user_invites_versions,
    :api_tokens_versions,
    :domains_versions,
    :brands_versions,
    :organizations_versions,
    :projects_versions,
    :people_versions,
    :project_roles_versions,
    :registrars_versions,
    :hosting_environments_versions,
    :network_accesses_versions,
    :external_services_versions,
    :value_streams_versions,
    :business_capabilities_versions,
    :datastores_versions,
    :architecture_constraints_versions
  ]

  def change do
    for table_name <- @version_tables do
      alter table(table_name) do
        add :actor_id, :bigint
      end
    end
  end
end
