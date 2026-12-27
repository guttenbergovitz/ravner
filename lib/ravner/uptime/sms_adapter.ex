defmodule Ravner.Uptime.SmsAdapter do
  @moduledoc """
  Behaviour for SMS delivery adapters.

  A provider saved in the delivery settings comes first. Without one, or with credentials
  missing, the provider and credentials set on the server apply.
  """

  @callback send_sms(to :: String.t(), body :: String.t(), opts :: keyword()) ::
              {:ok, reference_id :: String.t()} | {:error, reason :: term()}

  alias Ravner.DeliverySettings
  alias Ravner.Uptime.SmsAdapters

  @adapters %{"twilio" => SmsAdapters.Twilio, "aws_sns" => SmsAdapters.AwsSns}

  @doc """
  Returns the currently configured adapter module.
  """
  def adapter, do: elem(current(), 0)

  @doc "The adapter module of a provider."
  def adapter_for(provider), do: @adapters[provider]

  @doc "Sends with a given provider and credentials, for a test before they are saved."
  def send_with(provider, credentials, to, body) do
    Map.fetch!(@adapters, provider).send_sms(to, body, credentials: credentials)
  end

  defp current do
    provider = DeliverySettings.current_sms_provider()

    case @adapters[provider] && DeliverySettings.sms_credentials(provider) do
      nil -> {Application.get_env(:ravner, :uptime_sms_adapter, SmsAdapters.Log), []}
      credentials -> {@adapters[provider], [credentials: credentials]}
    end
  end

  @doc """
  Sends an SMS using the configured adapter.
  """
  def send_sms(to, body, opts \\ []) do
    {adapter, config} = current()
    adapter.send_sms(to, body, Keyword.merge(config, opts))
  end
end
