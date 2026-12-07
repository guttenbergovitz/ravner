defmodule Ravner.Inventory.ApplicationDependency do
  @moduledoc """
  Directed M:N dependency edge between two `Ravner.Inventory.Application` records
  (ADR 0013).

  Models internal application relationships such as:
  - Storefront -> Headless Magento (`headless_backend`)
  - Storefront -> `pim-plug` ETL (`etl_datasource`)
  - Web Portal -> Storelocator (`webcomponent`)
  - Service -> Internal API (`api`, `auth`, `event_stream`)
  """
  use Ash.Resource,
    domain: Ravner.Inventory.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @dependency_types ~w(headless_backend etl_datasource api webcomponent auth event_stream other)

  @spec dependency_types() :: [String.t()]
  def dependency_types, do: @dependency_types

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
    table("application_dependencies")
    repo(Ravner.Repo)
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)
      accept([:source_application_id, :target_application_id, :dependency_type, :notes])
      validate(compare(:source_application_id, is_not_equal: {:_ref, :target_application_id}))
    end

    update :update do
      primary?(true)
      accept([:dependency_type, :notes])
    end
  end

  attributes do
    integer_primary_key(:id)

    attribute :dependency_type, :string do
      default("api")
      allow_nil?(false)
      public?(true)
    end

    attribute(:notes, :string, public?: true)

    create_timestamp(:inserted_at, type: :utc_datetime)
    update_timestamp(:updated_at, type: :utc_datetime)
  end

  relationships do
    belongs_to :source_application, Ravner.Inventory.Application,
      allow_nil?: false,
      attribute_type: :integer

    belongs_to :target_application, Ravner.Inventory.Application,
      allow_nil?: false,
      attribute_type: :integer
  end

  identities do
    identity(:unique_edge, [:source_application_id, :target_application_id, :dependency_type])
  end
end
