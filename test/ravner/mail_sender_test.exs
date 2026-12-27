defmodule Ravner.MailSenderTest do
  use Ravner.DataCase, async: false

  import Swoosh.TestAssertions

  alias Ravner.Accounts.UserNotifier
  alias Ravner.DeliverySettings
  alias Ravner.Uptime.UptimeNotifier

  test "login and uptime e-mails use the sender saved in the interface" do
    DeliverySettings.set("email_from_name", "Acme Ops")
    DeliverySettings.set("email_from_address", "ops@acme.test")

    UserNotifier.deliver_update_email_instructions(%{email: "a@example.com"}, "https://x")
    assert_email_sent(from: {"Acme Ops", "ops@acme.test"})

    UptimeNotifier.deliver_incident_open("a@example.com", "x.example.com", DateTime.utc_now())
    assert_email_sent(from: {"Ravner Uptime", "ops@acme.test"})
  end

  test "without a saved sender the server configuration applies" do
    Application.put_env(:ravner, :mail_from, "server@acme.test")
    on_exit(fn -> Application.delete_env(:ravner, :mail_from) end)

    UserNotifier.deliver_update_email_instructions(%{email: "a@example.com"}, "https://x")
    assert_email_sent(from: {"Ravner", "server@acme.test"})

    UptimeNotifier.deliver_incident_open("a@example.com", "x.example.com", DateTime.utc_now())
    assert_email_sent(from: {"Ravner Uptime", "uptime@example.com"})
  end
end
