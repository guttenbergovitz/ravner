defmodule Ravner.Governance.RiskSnapshots do
  @moduledoc """
  Pure-Ecto time-series service capturing daily portfolio risk snapshots and
  computing trend deltas for `/dashboard` and Weekly Executive Digests (ADR 0021).
  """

  import Ecto.Query

  alias Ravner.{Domains, Inventory, Repo, SecurityScans, Uptime}
  alias Ravner.Governance.PortfolioRiskSnapshot

  @doc """
  Captures (or idempotently updates) the portfolio risk snapshot for `date` (defaults to today UTC).
  """
  @spec capture_snapshot(Date.t()) ::
          {:ok, PortfolioRiskSnapshot.t()} | {:error, Ecto.Changeset.t()}
  def capture_snapshot(date \\ Date.utc_today()) do
    stats = Domains.dashboard_stats()
    sec = SecurityScans.portfolio_security_summary()
    triage = Inventory.triage_summary()
    repo_stats = Inventory.repository_stats()

    active_outages =
      Uptime.list_monitored_domains()
      |> Enum.count(&(&1.is_up == false))

    critical_apps_missing_owner =
      Inventory.list_applications()
      |> Enum.count(fn app ->
        app.criticality in ["mission_critical", "tier_1"] and is_nil(app.technical_owner_id)
      end)

    metrics = %{
      snapshot_date: date,
      total_domains: stats.total,
      primary_ssl_expired: stats.ssl.expired || 0,
      primary_ssl_soon_14d: Map.get(stats.ssl, :soon_14d, 0) || 0,
      critical_findings: sec.critical,
      high_findings: sec.high,
      active_secrets: repo_stats.secrets_count,
      unclassified_assets: triage.total,
      critical_apps_missing_owner: critical_apps_missing_owner,
      active_outages: active_outages
    }

    score = compute_composite_risk_score(metrics)
    attrs = Map.put(metrics, :composite_risk_score, score)

    %PortfolioRiskSnapshot{}
    |> PortfolioRiskSnapshot.changeset(attrs)
    |> Repo.insert(
      on_conflict:
        {:replace,
         [
           :total_domains,
           :primary_ssl_expired,
           :primary_ssl_soon_14d,
           :critical_findings,
           :high_findings,
           :active_secrets,
           :unclassified_assets,
           :critical_apps_missing_owner,
           :active_outages,
           :composite_risk_score,
           :updated_at
         ]},
      conflict_target: [:snapshot_date],
      returning: true
    )
  end

  @doc """
  Lists the most recent `days` snapshots in chronological order (`snapshot_date ASC`).
  """
  @spec list_recent_snapshots(pos_integer()) :: [PortfolioRiskSnapshot.t()]
  def list_recent_snapshots(days \\ 30) do
    cutoff = Date.add(Date.utc_today(), -days)

    from(s in PortfolioRiskSnapshot,
      where: s.snapshot_date >= ^cutoff,
      order_by: [asc: s.snapshot_date]
    )
    |> Repo.all()
  end

  @doc """
  Computes a bounded 0–100 composite risk score (0 = clean, 100 = severe exposure).
  """
  @spec compute_composite_risk_score(map()) :: non_neg_integer()
  def compute_composite_risk_score(metrics) do
    raw =
      (metrics[:active_outages] || 0) * 18 +
        (metrics[:active_secrets] || 0) * 15 +
        (metrics[:critical_findings] || 0) * 10 +
        (metrics[:primary_ssl_expired] || 0) * 8 +
        (metrics[:critical_apps_missing_owner] || 0) * 6 +
        (metrics[:high_findings] || 0) * 3 +
        (metrics[:primary_ssl_soon_14d] || 0) * 2 +
        min(metrics[:unclassified_assets] || 0, 20)

    min(100, max(0, raw))
  end

  @doc """
  Computes the delta between the latest snapshot and the earliest snapshot within the window.
  Returns `nil` if fewer than 2 snapshots exist.
  """
  @spec score_delta([PortfolioRiskSnapshot.t()]) :: integer() | nil
  def score_delta(snapshots) when length(snapshots) >= 2 do
    first = List.first(snapshots)
    last = List.last(snapshots)
    last.composite_risk_score - first.composite_risk_score
  end

  def score_delta(_), do: nil
end
