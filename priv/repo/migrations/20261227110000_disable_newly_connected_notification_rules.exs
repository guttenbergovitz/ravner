defmodule Ravner.Repo.Migrations.DisableNewlyConnectedNotificationRules do
  use Ecto.Migration

  # These rules never sent anything, so their "enabled" flag was never a decision to send.
  # Now that events reach them, an administrator switches them on after checking recipients.
  def up do
    execute """
    UPDATE notification_rules SET enabled = false
    WHERE event_type IN
      ('secret_leak', 'critical_cve', 'high_cve', 'ssl_expiry_urgent', 'ssl_expiry_warning')
    """
  end

  def down, do: :ok
end
