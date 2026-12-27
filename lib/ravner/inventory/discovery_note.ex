defmodule Ravner.Inventory.DiscoveryNote do
  @moduledoc """
  What somebody told us about a domain, optionally about the application on it.

  Discovery starts from people's memory, so a note keeps the source (`source_name`, and
  `source_person_id` when that person is in the directory) and tells an assumption from a
  confirmed fact and from one that turned out wrong (`denied`). `confirmed_at` and
  `confirmed_by_id` say when and by whom it was answered, either way.
  """
  use Ash.Resource,
    domain: Ravner.Inventory.AshDomain,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  policies do
    policy action_type(:read) do
      authorize_if({Ravner.Accounts.ScopeReadCheck, []})
    end

    policy action_type([:create, :destroy]) do
      authorize_if(actor_attribute_equals(:role, :admin))
      authorize_if(actor_attribute_equals(:role, :editor))
    end

    policy action(:set_link) do
      authorize_if(actor_attribute_equals(:role, :admin))
      authorize_if(actor_attribute_equals(:role, :editor))
    end

    # The person a statement comes from may answer for it, whatever their role.
    policy action([:confirm, :deny]) do
      authorize_if(actor_attribute_equals(:role, :admin))
      authorize_if(actor_attribute_equals(:role, :editor))
      authorize_if({Ravner.Inventory.NoteSourceCheck, []})
    end
  end

  postgres do
    table("discovery_notes")
    repo(Ravner.Repo)
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)

      accept([
        :domain_id,
        :application_id,
        :body,
        :source_name,
        :source_person_id,
        :certainty,
        :recorded_by_id,
        :confirmed_at,
        :confirmed_by_id
      ])
    end

    update :confirm do
      accept([:confirmed_by_id])
      change(set_attribute(:certainty, "confirmed"))
      change(set_attribute(:confirmed_at, &DateTime.utc_now/0))
    end

    # `Ravner.Inventory.DiscoveryLinks` creates and withdraws the link.
    update :set_link do
      accept([:link_token_hash, :link_expires_at])
    end

    update :deny do
      accept([:confirmed_by_id])
      change(set_attribute(:certainty, "denied"))
      change(set_attribute(:confirmed_at, &DateTime.utc_now/0))
    end
  end

  attributes do
    integer_primary_key(:id)

    attribute(:body, :string, allow_nil?: false, public?: true)
    attribute(:source_name, :string, public?: true, constraints: [max_length: 255])

    attribute :certainty, :string do
      default("assumed")
      allow_nil?(false)
      public?(true)
      constraints(match: ~r/^(assumed|confirmed|denied)$/)
    end

    attribute(:confirmed_at, :utc_datetime, public?: true)

    attribute(:link_token_hash, :binary, sensitive?: true)
    attribute(:link_expires_at, :utc_datetime)
    attribute(:link_answered_at, :utc_datetime)
    attribute(:link_comment, :string)

    create_timestamp(:inserted_at, type: :utc_datetime)
    update_timestamp(:updated_at, type: :utc_datetime)
  end

  relationships do
    belongs_to :domain, Ravner.Domains.Domain,
      domain: Ravner.Domains.AshDomain,
      allow_nil?: false,
      attribute_type: :integer

    belongs_to(:application, Ravner.Inventory.Application, attribute_type: :integer)
    belongs_to(:source_person, Ravner.Inventory.Person, attribute_type: :integer)

    belongs_to :recorded_by, Ravner.Accounts.UserResource,
      domain: Ravner.Accounts.AshDomain,
      attribute_type: :integer

    belongs_to :confirmed_by, Ravner.Accounts.UserResource,
      domain: Ravner.Accounts.AshDomain,
      attribute_type: :integer
  end
end
