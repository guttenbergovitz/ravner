defmodule Ravner.Workers.WeeklyExecutiveDigestWorker do
  @moduledoc """
  Scheduled Oban Cron worker sending a concise Weekly Executive Readiness Digest
  to active `:admin` recipients when `weekly_digest_enabled` is enabled in
  `Ravner.DeliverySettings` (ADR 0021).
  """
  use Oban.Worker, queue: :notifications, max_attempts: 3

  import Ecto.Query, only: [where: 3, select: 3]
  import Swoosh.Email
  require Logger

  alias Ravner.Accounts.User
  alias Ravner.{DeliverySettings, Mailer, Repo}
  alias Ravner.Governance.ExecutiveReport

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"force" => true}}) do
    deliver_now()
  end

  def perform(%Oban.Job{}) do
    if DeliverySettings.get("weekly_digest_enabled") == "true" do
      deliver_now()
    else
      :ok
    end
  end

  @doc """
  Builds the Executive Report and delivers the digest email to all active admins.
  """
  @spec deliver_now() :: :ok | {:error, term()}
  def deliver_now do
    recipients =
      User
      |> where([u], u.role == :admin and u.active == true and not is_nil(u.email))
      |> select([u], u.email)
      |> Repo.all()
      |> Enum.uniq()

    if recipients == [] do
      :ok
    else
      report = ExecutiveReport.build()
      markdown = ExecutiveReport.to_markdown(report)
      from_name = DeliverySettings.get("email_from_name") || "Ravner"
      from_addr = DeliverySettings.get("email_from_address") || "noreply@ravner.local"
      date = Calendar.strftime(report.generated_at, "%Y-%m-%d")

      email =
        new()
        |> to(recipients)
        |> from({from_name, from_addr})
        |> subject(
          "[Ravner] Weekly Executive Readiness Digest — #{date} (Risk #{report.risk_score}/100)"
        )
        |> text_body(markdown)

      case Mailer.deliver(email) do
        {:ok, _} ->
          :ok

        {:error, reason} ->
          Logger.warning("WeeklyExecutiveDigestWorker delivery failed: #{inspect(reason)}")
          {:error, reason}
      end
    end
  end
end
