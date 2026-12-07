defmodule Ravner.Inventory.ApplicationDomain do
  @moduledoc """
  Many-to-many join resource connecting `Ravner.Inventory.Application` to
  `Ravner.Domains.Domain` with routing metadata (`mount_path` and `role`, ADR 0013).

  Supports multi-app domain topologies such as hybrid CMS + headless commerce
  (`/` Payload CMS + `/shop` Headless Magento + embedded Storelocator WebComponent).
  """
  use Ash.Resource,
    domain: Ravner.Inventory.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @roles ~w(primary path_proxy webcomponent api other)

  @spec roles() :: [String.t()]
  def roles, do: @roles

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
    table("application_domains")
    repo(Ravner.Repo)
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)
      accept([:application_id, :domain_id, :mount_path, :role])
    end

    update :update do
      primary?(true)
      accept([:mount_path, :role])
    end
  end

  attributes do
    integer_primary_key(:id)

    attribute :mount_path, :string do
      default("/")
      allow_nil?(false)
      public?(true)
    end

    attribute :role, :string do
      default("primary")
      allow_nil?(false)
      public?(true)
    end

    create_timestamp(:inserted_at, type: :utc_datetime)
    update_timestamp(:updated_at, type: :utc_datetime)
  end

  relationships do
    belongs_to :application, Ravner.Inventory.Application,
      allow_nil?: false,
      attribute_type: :integer

    belongs_to :domain, Ravner.Domains.Domain,
      domain: Ravner.Domains.AshDomain,
      allow_nil?: false,
      attribute_type: :integer
  end

  identities do
    identity(:unique_mount, [:application_id, :domain_id, :mount_path])
  end
end
