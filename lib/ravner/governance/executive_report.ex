defmodule Ravner.Governance.ExecutiveReport do
  @moduledoc """
  Builds a board- and audit-ready Executive Readiness Report combining current
  operational metrics, 30-day risk score deltas, critical application ownership
  readiness, upcoming 30-day renewals, and active risk exceptions (ADR 0021).
  """

  alias Ravner.{Domains, Inventory, SecurityScans, Uptime}
  alias Ravner.Governance.{RiskExceptions, RiskSnapshots}

  @type report :: %{
          generated_at: DateTime.t(),
          risk_score: non_neg_integer(),
          score_delta_30d: integer() | nil,
          stats: map(),
          security: map(),
          triage: map(),
          active_outages: non_neg_integer(),
          critical_apps: [map()],
          upcoming_renewals_30d: [map()],
          active_risk_exceptions: [map()],
          recent_snapshots: [map()]
        }

  @spec build() :: report()
  def build do
    stats = Domains.dashboard_stats()
    security = SecurityScans.portfolio_security_summary()
    triage = Inventory.triage_summary()
    repo_stats = Inventory.repository_stats()

    active_outages =
      Uptime.list_monitored_domains()
      |> Enum.count(&(&1.is_up == false))

    critical_apps =
      Inventory.list_applications()
      |> Enum.filter(&(&1.criticality in ["mission_critical", "tier_1"]))
      |> Enum.sort_by(fn app ->
        {if(app.criticality == "mission_critical", do: 0, else: 1),
         if(is_nil(app.technical_owner_id), do: 0, else: 1), app.name}
      end)

    critical_missing_owner = Enum.count(critical_apps, &is_nil(&1.technical_owner_id))

    risk_score =
      RiskSnapshots.compute_composite_risk_score(%{
        active_outages: active_outages,
        active_secrets: repo_stats.secrets_count,
        critical_findings: security.critical,
        high_findings: security.high,
        primary_ssl_expired: stats.ssl.expired || 0,
        primary_ssl_soon_14d: Map.get(stats.ssl, :soon_14d, 0) || 0,
        critical_apps_missing_owner: critical_missing_owner,
        unclassified_assets: triage.total
      })

    snapshots = RiskSnapshots.list_recent_snapshots(30)
    renewals_30d = Domains.list_renewals() |> Enum.filter(&(&1.days_remaining <= 30))
    active_exceptions = RiskExceptions.list_active_risk_exceptions()

    %{
      generated_at: DateTime.utc_now(),
      risk_score: risk_score,
      score_delta_30d: RiskSnapshots.score_delta(snapshots),
      stats: stats,
      security: security,
      triage: triage,
      active_outages: active_outages,
      critical_apps: critical_apps,
      upcoming_renewals_30d: renewals_30d,
      active_risk_exceptions: active_exceptions,
      recent_snapshots: snapshots
    }
  end

  @spec to_markdown(report()) :: String.t()
  def to_markdown(report) do
    date = Calendar.strftime(report.generated_at, "%Y-%m-%d %H:%M UTC")
    ssl_attention = (report.stats.ssl.expired || 0) + Map.get(report.stats.ssl, :soon_14d, 0)

    delta_str =
      case report.score_delta_30d do
        nil -> "N/A"
        d when d > 0 -> "+#{d} pts"
        d -> "#{d} pts"
      end

    apps_lines =
      if report.critical_apps == [] do
        "- None registered."
      else
        Enum.map_join(report.critical_apps, "\n", fn app ->
          owner =
            if app.technical_owner,
              do: "#{app.technical_owner.first_name} #{app.technical_owner.last_name}",
              else: "UNASSIGNED"

          "- **#{app.name}** (`#{app.criticality}`) — Tech Owner: #{owner}"
        end)
      end

    renewals_lines =
      if report.upcoming_renewals_30d == [] do
        "- No renewals due within 30 days."
      else
        report.upcoming_renewals_30d
        |> Enum.take(15)
        |> Enum.map_join("\n", fn item ->
          "- `[#{String.upcase(to_string(item.kind))}]` **#{item.title}** — expires #{Calendar.strftime(item.expires_at, "%Y-%m-%d")} (#{item.days_remaining}d)"
        end)
      end

    """
    # Ravner Executive Readiness Report
    Generated: #{date}

    ## Portfolio Risk Summary
    - **Composite Risk Score**: #{report.risk_score}/100 (30d delta: #{delta_str})
    - **Active Outages**: #{report.active_outages}
    - **Primary SSL Attention (Expired / <= 14d)**: #{ssl_attention}
    - **Critical Security Findings**: #{report.security.critical} (High: #{report.security.high})
    - **Unclassified Assets (Triage Queue)**: #{report.triage.total}
    - **Active Risk Exceptions**: #{length(report.active_risk_exceptions)}

    ## Critical Applications Ownership
    #{apps_lines}

    ## Upcoming Renewals (<= 30 days)
    #{renewals_lines}
    """
  end
end
