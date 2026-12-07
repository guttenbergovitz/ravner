defmodule Ravner.Governance.PortfolioRiskSnapshot do
  @moduledoc """
  Pure-Ecto daily time-series snapshot of portfolio risk and operational hygiene
  metrics for 30/90-day trend visualization and weekly executive digests (ADR 0021).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "portfolio_risk_snapshots" do
    field :snapshot_date, :date
    field :total_domains, :integer, default: 0
    field :primary_ssl_expired, :integer, default: 0
    field :primary_ssl_soon_14d, :integer, default: 0
    field :critical_findings, :integer, default: 0
    field :high_findings, :integer, default: 0
    field :active_secrets, :integer, default: 0
    field :unclassified_assets, :integer, default: 0
    field :critical_apps_missing_owner, :integer, default: 0
    field :active_outages, :integer, default: 0
    field :composite_risk_score, :integer, default: 0

    timestamps(type: :utc_datetime)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(snapshot, attrs) do
    snapshot
    |> cast(attrs, [
      :snapshot_date,
      :total_domains,
      :primary_ssl_expired,
      :primary_ssl_soon_14d,
      :critical_findings,
      :high_findings,
      :active_secrets,
      :unclassified_assets,
      :critical_apps_missing_owner,
      :active_outages,
      :composite_risk_score
    ])
    |> validate_required([:snapshot_date])
    |> unique_constraint(:snapshot_date)
  end
end
