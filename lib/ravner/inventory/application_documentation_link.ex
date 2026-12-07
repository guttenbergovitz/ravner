defmodule Ravner.Inventory.ApplicationDocumentationLink do
  @moduledoc """
  External documentation reference attached to a `Ravner.Inventory.Application`
  (Confluence pages, runbooks, architecture diagrams, API specs — ADR 0013).
  """
  use Ash.Resource,
    domain: Ravner.Inventory.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @kinds ~w(confluence runbook architecture api_docs design other)

  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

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
    table("application_documentation_links")
    repo(Ravner.Repo)
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)
      accept([:application_id, :title, :url, :kind])
    end

    update :update do
      primary?(true)
      accept([:title, :url, :kind])
    end
  end

  attributes do
    integer_primary_key(:id)

    attribute :title, :string do
      allow_nil?(false)
      public?(true)
    end

    attribute :url, :string do
      allow_nil?(false)
      public?(true)
    end

    attribute :kind, :string do
      default("confluence")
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
  end
end
