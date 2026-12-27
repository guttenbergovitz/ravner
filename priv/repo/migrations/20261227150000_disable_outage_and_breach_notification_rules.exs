defmodule Ravner.Repo.Migrations.DisableOutageAndBreachNotificationRules do
  use Ecto.Migration

  # These rules never sent anything, so their "enabled" flag was never a decision to send.
  # Outage policies keep working; an administrator switches the rules on when ready.
  def up do
    execute """
    UPDATE notification_rules SET enabled = false
    WHERE event_type IN ('uptime_down', 'uptime_recovered', 'breach_finding')
    """
  end

  def down, do: :ok
end
