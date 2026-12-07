defmodule Ravner.Inventory.ApplicationRepository do
  @moduledoc """
  Many-to-many join resource connecting `Ravner.Inventory.Application` to
  `Ravner.Inventory.ProjectRepository` (ADR 0012).

  Allows one repository (for example a shared feature-flagged codebase) to serve
  multiple Applications across brands/projects without duplicating repository
  records or security scans, and allows one Application to compose multiple
  repositories (`frontend`, `backend`, `infra`, etc.).
  """
  use Ash.Resource,
    domain: Ravner.Inventory.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  policies do
    policy action_type(:read) do
      authorize_if({Ravner.Accounts.ScopeReadCheck, []})
    end

    policy action_type([:create, :update, :destroy]) do
      authorize_if(actor_attribute_equals(:role, :admin))
      authorize_if(actor_attribute_equals(:role, :editor))
    end
  end

  postgres do
    table("application_repositories")
    repo(Ravner.Repo)
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)
      accept([:application_id, :project_repository_id, :role])
    end

    update :update do
      primary?(true)
      accept([:role])
    end
  end

  attributes do
    attribute :role, :string do
      default("primary")
      allow_nil?(false)
    end

    create_timestamp(:inserted_at, type: :utc_datetime)
    update_timestamp(:updated_at, type: :utc_datetime)
  end

  relationships do
    belongs_to :application, Ravner.Inventory.Application,
      primary_key?: true,
      allow_nil?: false,
      attribute_type: :integer

    belongs_to :project_repository, Ravner.Inventory.ProjectRepository,
      primary_key?: true,
      allow_nil?: false,
      attribute_type: :integer
  end
end
