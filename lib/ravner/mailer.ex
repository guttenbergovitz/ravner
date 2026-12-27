defmodule Ravner.Mailer do
  @moduledoc """
  Application mailer built on Swoosh.

  Supports dynamic runtime delivery adapter resolution based on `Ravner.DeliverySettings`
  (AWS SES, SendGrid, SMTP, Local/Test).
  """
  use Boundary, top_level?: true, deps: [Ravner.DeliverySettings]

  use Swoosh.Mailer, otp_app: :ravner

  alias Ravner.DeliverySettings

  def deliver(email, config \\ []) do
    adapter_config =
      adapter_config(DeliverySettings.current_email_provider(), &DeliverySettings.get/1)

    config = Keyword.merge(adapter_config, config)
    super(email, config)
  end

  @doc "Adapter options of a provider. `get` reads a setting, saved or still being entered."
  @spec adapter_config(String.t(), (String.t() -> String.t() | nil)) :: keyword()
  def adapter_config(provider, get) do
    if Application.get_env(:ravner, __MODULE__)[:adapter] == Swoosh.Adapters.Test do
      [adapter: Swoosh.Adapters.Test]
    else
      case provider do
        "aws_ses" ->
          [
            adapter: Swoosh.Adapters.AmazonSES,
            region: get.("email_ses_region") || "us-east-1",
            access_key: get.("email_ses_access_key"),
            secret: get.("email_ses_secret_key")
          ]

        "sendgrid" ->
          [
            adapter: Swoosh.Adapters.Sendgrid,
            api_key: get.("email_sendgrid_api_key")
          ]

        "mailgun" ->
          [
            adapter: Swoosh.Adapters.Mailgun,
            api_key: get.("email_mailgun_api_key"),
            domain: get.("email_mailgun_domain")
          ]

        "postmark" ->
          [
            adapter: Swoosh.Adapters.Postmark,
            api_key: get.("email_postmark_api_key")
          ]

        _ ->
          smtp_config(get)
      end
    end
  end

  defp smtp_config(get) do
    host = get.("email_smtp_host")
    server_host = System.get_env("SMTP_HOST")
    # The server account is only for the server's own mail host.
    account = fn name -> if host in [nil, "", server_host], do: System.get_env(name) end

    [
      adapter: Swoosh.Adapters.SMTP,
      relay: host || server_host,
      port:
        (get.("email_smtp_port") || System.get_env("SMTP_PORT") || "587") |> String.to_integer(),
      username: get.("email_smtp_username") || account.("SMTP_USERNAME"),
      password: get.("email_smtp_password") || account.("SMTP_PASSWORD"),
      tls: :if_available,
      auth: :if_available
    ]
  end
end
