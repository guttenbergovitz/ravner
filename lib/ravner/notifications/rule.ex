defmodule Ravner.Notifications.Rule do
  @moduledoc """
  Ash governance resource defining per-event notification routing rules,
  target owner groups (functional, business, security admins), delivery channels,
  cooldown windows, and business escalation delays.

  All administrative changes are audited via `AshPaperTrail` and `VersionActor`.
  """
  use Ash.Resource,
    domain: Ravner.Notifications.AshDomain,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshPaperTrail.Resource],
    authorizers: [Ash.Policy.Authorizer]

  @event_types [
    "uptime_down",
    "uptime_recovered",
    "secret_leak",
    "critical_cve",
    "high_cve",
    "ssl_expiry_urgent",
    "ssl_expiry_warning",
    "breach_finding",
    "domain_finding"
  ]

  @allowed_channels ["email", "slack", "teams", "discord", "telegram", "sms"]

  @spec event_types() :: [String.t()]
  def event_types, do: @event_types

  @spec allowed_channels() :: [String.t()]
  def allowed_channels, do: @allowed_channels

  postgres do
    table("notification_rules")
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
      authorize_if(actor_attribute_equals(:role, :admin))
      authorize_if(actor_attribute_equals(:role, :editor))
      authorize_if(actor_attribute_equals(:role, :viewer))
    end

    policy action_type([:create, :update, :destroy]) do
      authorize_if(actor_attribute_equals(:role, :admin))
    end
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      primary?(true)

      accept([
        :event_type,
        :label,
        :description,
        :enabled,
        :notify_functional_owners,
        :notify_business_owners,
        :notify_security_admins,
        :channels,
        :cooldown_minutes,
        :business_escalation_minutes
      ])

      validate(one_of(:event_type, @event_types))
      validate({Ravner.Notifications.RuleValidateChannels, []})
    end

    update :update do
      primary?(true)
      require_atomic?(false)

      accept([
        :label,
        :description,
        :enabled,
        :notify_functional_owners,
        :notify_business_owners,
        :notify_security_admins,
        :channels,
        :cooldown_minutes,
        :business_escalation_minutes
      ])

      validate({Ravner.Notifications.RuleValidateChannels, []})
    end

    update :toggle_enabled do
      require_atomic?(false)
      accept([:enabled])
    end

    update :reset_rule do
      require_atomic?(false)

      accept([
        :label,
        :description,
        :enabled,
        :notify_functional_owners,
        :notify_business_owners,
        :notify_security_admins,
        :channels,
        :cooldown_minutes,
        :business_escalation_minutes
      ])

      validate({Ravner.Notifications.RuleValidateChannels, []})
    end
  end

  attributes do
    integer_primary_key(:id)

    attribute :event_type, :string do
      allow_nil?(false)
      public?(true)
    end

    attribute :label, :string do
      allow_nil?(false)
      public?(true)
    end

    attribute :description, :string do
      public?(true)
    end

    attribute :enabled, :boolean do
      default(true)
      allow_nil?(false)
      public?(true)
    end

    attribute :notify_functional_owners, :boolean do
      default(true)
      allow_nil?(false)
      public?(true)
    end

    attribute :notify_business_owners, :boolean do
      default(false)
      allow_nil?(false)
      public?(true)
    end

    attribute :notify_security_admins, :boolean do
      default(false)
      allow_nil?(false)
      public?(true)
    end

    attribute :channels, {:array, :string} do
      default(["email"])
      allow_nil?(false)
      public?(true)
    end

    attribute :cooldown_minutes, :integer do
      default(60)
      allow_nil?(false)
      public?(true)
      constraints(min: 0, max: 10_080)
    end

    attribute :business_escalation_minutes, :integer do
      default(0)
      allow_nil?(false)
      public?(true)
      constraints(min: 0, max: 1_440)
    end

    create_timestamp(:inserted_at, type: :utc_datetime, public?: true)
    update_timestamp(:updated_at, type: :utc_datetime, public?: true)
  end

  identities do
    identity(:unique_event_type, [:event_type])
  end
end
