defmodule Ravner do
  @moduledoc """
  Ravner keeps the contexts that define your domain
  and business logic.

  Contexts are also responsible for managing your data, regardless
  if it comes from the database, an external API or others.
  """
  use Boundary,
    deps: [
      Ravner.DeliverySettings,
      Ravner.Formatting,
      Ravner.Mailer,
      Ravner.Repo,
      Ravner.ScanConfig,
      Ravner.SystemCommand
    ],
    exports: [
      A11y,
      Crypto.Backfill,
      Crypto.Keyring,
      Crypto.TokenStore,
      Accounts,
      Accounts.ApiToken,
      Accounts.DeliveryHierarchy,
      Accounts.OidcClient,
      Accounts.Scope,
      Accounts.ScopeResolver,
      Accounts.SsoPolicy,
      Accounts.User,
      Accounts.UserResource,
      ActivityLog,
      ActivityLog.Quotes,
      Admin.Backups,
      Admin.SystemOps,
      ApiKeys,
      ApiKeys.ApiKey,
      Architecture.ArchiMateSerializer,
      Architecture.D2Serializer,
      Architecture.MermaidSerializer,
      Architecture.ProjectGraph,
      Architecture.TopologyGraph,
      BreachFindingCtx,
      ChangesetErrors,
      Domains,
      Domains.AshDomain,
      Domains.Domain,
      Domains.DomainMetadata,
      Domains.DriftDetector,
      Domains.DriftEvent,
      Governance.AshDomain,
      Governance.ComplianceEvaluator,
      Governance.ComplianceScope,
      Governance.ExecutiveReport,
      Governance.PortfolioRiskSnapshot,
      Governance.RiskException,
      Governance.RiskExceptions,
      Governance.RiskScore,
      Governance.RiskSnapshots,
      Governance.VersionActor,
      Governance.Impersonation,
      Workers.WeeklyExecutiveDigestWorker,
      Integrations.Connections,
      Integrations.ExternalTicket,
      Integrations.IssueTracker,
      Integrations.VCS,
      Integrations.VcsIntegration,
      Inventory,
      Inventory.Application,
      Inventory.ArchitectureConstraint,
      Inventory.AshDomain,
      Inventory.Brand,
      Inventory.BusinessCapability,
      Inventory.Datastore,
      Inventory.ClueCollection,
      Inventory.DiscoveryClues,
      Inventory.DiscoveryLinks,
      Inventory.DiscoveryNote,
      Inventory.DiscoveryProgress,
      Inventory.InfrastructureNode,
      Inventory.Organization,
      Inventory.OwnershipStats,
      Inventory.Person,
      Inventory.Project,
      Inventory.ValueStream,
      Lighthouse,
      Notifications,
      Notifications.AshDomain,
      Notifications.Rule,
      Notifications.Preview,
      Notifications.Rules,
      Scans,
      Scans.Dns,
      Scans.Http,
      Scans.RepoScanner,
      Scans.SbomSerializer,
      Scans.TechFingerprint,
      Scans.Whois,
      SecurityScans,
      SecurityScans.AliasCheck,
      SecurityScans.FindingHistory,
      Telemetry.EventBuffer,
      Telemetry.Oban,
      Telemetry.PrometheusSerializer,
      Telemetry.Synthetic,
      Uptime,
      Uptime.Notifications,
      Uptime.NotificationsAdmin,
      Uptime.SmsAdapter
    ]

  @doc """
  Returns the configured Phoenix endpoint module without creating a compile-time
  cycle from `Ravner` to `RavnerWeb`.
  """
  @spec endpoint() :: module()
  def endpoint do
    Application.fetch_env!(:ravner, :endpoint)
  end

  @doc """
  Returns the base URL of the configured Phoenix endpoint.
  """
  @spec endpoint_url() :: String.t()
  def endpoint_url do
    endpoint().url()
  end

  @doc """
  Returns the configured `secret_key_base` from the Phoenix endpoint config.
  """
  @spec secret_key_base() :: String.t()
  def secret_key_base do
    ep = endpoint()

    Application.get_env(:ravner, ep)[:secret_key_base] ||
      ep.config(:secret_key_base) ||
      raise "secret_key_base is not configured for #{inspect(ep)}"
  end
end
