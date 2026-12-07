defmodule Ravner.Workers.PortfolioRiskSnapshotWorker do
  @moduledoc """
  Daily Oban Cron worker capturing an idempotent `PortfolioRiskSnapshot`
  and sweeping overdue `RiskException` records (ADR 0021).
  """
  use Oban.Worker, queue: :default, max_attempts: 3

  alias Ravner.Governance.{RiskExceptions, RiskSnapshots}

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    _expired = RiskExceptions.expire_overdue_exceptions()

    case RiskSnapshots.capture_snapshot() do
      {:ok, _snapshot} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end
end
