defmodule Ravner.Inventory.InfrastructureNode do
  @moduledoc """
  Ash governance resource representing an intermediate infrastructure component
  supporting an application (e.g., Load Balancer, WAF/CDN, Reverse Proxy,
  VPN Gateway, Message Broker, Cache Cluster, Bastion).

  Audited via `AshPaperTrail` and `VersionActor`.
  """
  use Ash.Resource,
    domain: Ravner.Inventory.AshDomain,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshPaperTrail.Resource],
    authorizers: [Ash.Policy.Authorizer]

  import Ecto.Changeset

  @node_types [
    "load_balancer",
    "waf_cdn",
    "reverse_proxy",
    "vpn_gateway",
    "message_broker",
    "cache_cluster",
    "bastion",
    "other"
  ]

  @roles ["ingress", "egress", "internal", "security", "messaging"]

  @spec node_types() :: [String.t()]
  def node_types, do: @node_types

  @spec roles() :: [String.t()]
  def roles, do: @roles

  @spec node_type_label(String.t() | nil) :: String.t()
  def node_type_label("load_balancer"), do: "Load Balancer"
  def node_type_label("waf_cdn"), do: "WAF / CDN"
  def node_type_label("reverse_proxy"), do: "Reverse Proxy"
  def node_type_label("vpn_gateway"), do: "VPN Gateway"
  def node_type_label("message_broker"), do: "Message Broker"
  def node_type_label("cache_cluster"), do: "Cache Cluster"
  def node_type_label("bastion"), do: "Bastion Host"
  def node_type_label("other"), do: "Infrastructure"
  def node_type_label(other) when is_binary(other), do: other
  def node_type_label(_), do: "Infrastructure"

  postgres do
    table("infrastructure_nodes")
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
      authorize_if({Ravner.Accounts.ScopeReadCheck, []})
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
        :name,
        :slug,
        :node_type,
        :role,
        :provider,
        :endpoint,
        :notes,
        :application_id,
        :hosting_environment_id
      ])

      validate(one_of(:node_type, @node_types))
      validate(one_of(:role, @roles))
    end

    update :update do
      primary?(true)
      require_atomic?(false)

      accept([
        :name,
        :slug,
        :node_type,
        :role,
        :provider,
        :endpoint,
        :notes,
        :application_id,
        :hosting_environment_id
      ])

      validate(one_of(:node_type, @node_types))
      validate(one_of(:role, @roles))
    end
  end

  attributes do
    integer_primary_key(:id)

    attribute :name, :string do
      allow_nil?(false)
      public?(true)
    end

    attribute :slug, :string do
      allow_nil?(false)
      public?(true)
    end

    attribute :node_type, :string do
      default("load_balancer")
      allow_nil?(false)
      public?(true)
    end

    attribute :role, :string do
      default("ingress")
      allow_nil?(false)
      public?(true)
    end

    attribute(:provider, :string, public?: true)
    attribute(:endpoint, :string, public?: true)
    attribute(:notes, :string, public?: true)
    attribute(:application_id, :integer, allow_nil?: false, public?: true)
    attribute(:hosting_environment_id, :integer, public?: true)

    create_timestamp(:inserted_at, type: :utc_datetime, public?: true)
    update_timestamp(:updated_at, type: :utc_datetime, public?: true)
  end

  relationships do
    belongs_to :application, Ravner.Inventory.Application,
      attribute_type: :integer,
      define_attribute?: false,
      source_attribute: :application_id

    belongs_to :hosting_environment, Ravner.Inventory.HostingEnvironment,
      attribute_type: :integer,
      define_attribute?: false,
      source_attribute: :hosting_environment_id
  end

  identities do
    identity(:unique_slug, [:slug])
  end

  def changeset(node, attrs) do
    node
    |> cast(attrs, [
      :name,
      :slug,
      :node_type,
      :role,
      :provider,
      :endpoint,
      :notes,
      :application_id,
      :hosting_environment_id
    ])
    |> validate_required([:name, :slug, :node_type, :role, :application_id])
    |> validate_inclusion(:node_type, @node_types)
    |> validate_inclusion(:role, @roles)
    |> unique_constraint(:slug)
  end
end
