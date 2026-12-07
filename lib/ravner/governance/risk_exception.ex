defmodule Ravner.Governance.RiskException do
  @moduledoc """
  Ash resource representing a formal, time-bounded risk acceptance / exception
  with approver tracking, mandatory expiration, and `AshPaperTrail` auditability (ADR 0021).
  """
  use Ash.Resource,
    domain: Ravner.Governance.AshDomain,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshPaperTrail.Resource],
    authorizers: [Ash.Policy.Authorizer]

  @target_types ~w(domain application repository)
  @statuses ~w(active expired revoked)

  postgres do
    table("risk_exceptions")
    repo(Ravner.Repo)
  end

  paper_trail do
    primary_key_type(:integer)
    change_tracking_mode(:changes_only)
    store_action_name?(true)
    reference_source?(false)
    mixin(Ravner.Governance.VersionActor)
  end

  policies do
    policy action_type(:read) do
      authorize_if(always())
    end

    policy action_type([:create, :update, :destroy]) do
      authorize_if(actor_attribute_equals(:role, :admin))
      authorize_if(actor_attribute_equals(:role, :editor))
    end
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)

      accept([
        :target_type,
        :target_id,
        :finding_ref,
        :title,
        :justification,
        :expires_at,
        :approved_by_id,
        :owner_person_id
      ])

      change(set_attribute(:status, "active"))
    end

    update :revoke do
      require_atomic?(false)
      accept([:revocation_reason])
      change(set_attribute(:status, "revoked"))

      change(fn changeset, _ctx ->
        Ash.Changeset.change_attribute(changeset, :revoked_at, DateTime.utc_now())
      end)
    end

    update :renew do
      require_atomic?(false)
      accept([:expires_at, :justification])
      change(set_attribute(:status, "active"))
      change(set_attribute(:revoked_at, nil))
      change(set_attribute(:revocation_reason, nil))
    end

    update :expire do
      require_atomic?(false)
      accept([])
      change(set_attribute(:status, "expired"))
    end
  end

  validations do
    validate(one_of(:target_type, @target_types))
    validate(one_of(:status, @statuses))
  end

  attributes do
    integer_primary_key(:id)

    attribute(:target_type, :string, allow_nil?: false, public?: true)
    attribute(:target_id, :integer, allow_nil?: false, public?: true)
    attribute(:finding_ref, :string, allow_nil?: false, public?: true)
    attribute(:title, :string, allow_nil?: false, public?: true)
    attribute(:justification, :string, allow_nil?: false, public?: true)
    attribute(:status, :string, default: "active", allow_nil?: false, public?: true)
    attribute(:expires_at, :utc_datetime, allow_nil?: false, public?: true)
    attribute(:revoked_at, :utc_datetime, public?: true)
    attribute(:revocation_reason, :string, public?: true)
    attribute(:approved_by_id, :integer, public?: true)
    attribute(:owner_person_id, :integer, public?: true)

    create_timestamp(:inserted_at, type: :utc_datetime, public?: true)
    update_timestamp(:updated_at, type: :utc_datetime, public?: true)
  end

  relationships do
    belongs_to :approved_by, Ravner.Accounts.UserResource,
      domain: Ravner.Accounts.AshDomain,
      attribute_type: :integer,
      define_attribute?: false,
      source_attribute: :approved_by_id

    belongs_to :owner_person, Ravner.Inventory.Person,
      domain: Ravner.Inventory.AshDomain,
      attribute_type: :integer,
      define_attribute?: false,
      source_attribute: :owner_person_id
  end

  @spec target_types() :: [String.t()]
  def target_types, do: @target_types

  @spec statuses() :: [String.t()]
  def statuses, do: @statuses
end
