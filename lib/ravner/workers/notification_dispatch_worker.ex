defmodule Ravner.Workers.NotificationDispatchWorker do
  @moduledoc """
  Unified Oban worker executing multi-channel notifications (Email, Slack,
  Microsoft Teams, Discord, Telegram, SMS) and delayed business-owner escalations.

  Every delivery attempt is logged to `notification_delivery_logs`.
  """
  use Oban.Worker, queue: :notifications, max_attempts: 3

  import Swoosh.Email
  require Logger

  alias Ravner.DeliverySettings
  alias Ravner.Notifications.{DeliveryLogs, Router, TelegramDispatcher, WebhookDispatcher}
  alias Ravner.Uptime
  alias Ravner.Uptime.SmsAdapter

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"action" => "escalate"} = args}) do
    downtime_window_id = args["downtime_window_id"]

    if Uptime.downtime_window_acknowledged?(downtime_window_id) do
      log_delivery(
        Map.put(args, "channel", "escalation"),
        "skipped",
        "Business escalation suppressed (incident ##{downtime_window_id} acknowledged or resolved)",
        nil
      )

      :ok
    else
      event_type = args["event_type"]
      payload = escalation_payload(args["payload"] || %{}, downtime_window_id)

      context = %{
        domain_id: args["domain_id"],
        project_id: args["project_id"],
        downtime_window_id: downtime_window_id
      }

      {:ok, _result} = Router.route_event(event_type, context, payload, stage: :escalation)
      :ok
    end
  end

  def perform(%Oban.Job{args: %{"channel" => "email"} = args}) do
    recipients = List.wrap(args["recipients"])
    event_type = args["event_type"] || "alert"
    payload = args["payload"] || %{}

    case deliver_emails(recipients, event_type, payload) do
      {:ok, count} ->
        log_delivery(args, "sent", "#{count} recipient(s): #{summarize_list(recipients)}", nil)
        :ok

      {:error, reason} ->
        log_delivery(args, "failed", summarize_list(recipients), format_reason(reason))
        {:error, reason}
    end
  end

  def perform(%Oban.Job{args: %{"channel" => ch} = args})
      when ch in ["slack", "teams", "discord"] do
    event_type = args["event_type"] || "alert"
    payload = args["payload"] || %{}

    case DeliverySettings.get("chatops_#{ch}_webhook_url") do
      url when is_binary(url) and url != "" ->
        case WebhookDispatcher.dispatch(url, ch, event_type, payload, webhook_opts()) do
          {:ok, _resp} ->
            log_delivery(args, "sent", "#{String.capitalize(ch)} webhook", nil)
            :ok

          {:error, reason} ->
            log_delivery(
              args,
              "failed",
              "#{String.capitalize(ch)} webhook",
              format_reason(reason)
            )

            {:error, reason}
        end

      _ ->
        log_delivery(args, "skipped", "#{String.capitalize(ch)} webhook", "Not configured")
        :ok
    end
  end

  def perform(%Oban.Job{args: %{"channel" => "telegram"} = args}) do
    event_type = args["event_type"] || "alert"
    payload = args["payload"] || %{}
    token = DeliverySettings.get("chatops_telegram_bot_token")
    chat_id = DeliverySettings.get("chatops_telegram_chat_id")

    case TelegramDispatcher.dispatch(token, chat_id, event_type, payload, telegram_opts()) do
      {:ok, _resp} ->
        log_delivery(args, "sent", "Telegram chat #{chat_id}", nil)
        :ok

      {:error, :missing_credentials} ->
        log_delivery(args, "skipped", "Telegram", "Missing credentials")
        :ok

      {:error, reason} ->
        log_delivery(args, "failed", "Telegram chat #{chat_id}", format_reason(reason))
        {:error, reason}
    end
  end

  def perform(%Oban.Job{args: %{"channel" => "sms"} = args}) do
    recipients = List.wrap(args["recipients"])
    event_type = args["event_type"] || "alert"
    payload = args["payload"] || %{}
    body = build_sms_body(event_type, payload)

    results = Enum.map(recipients, &SmsAdapter.send_sms(&1, body))

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil ->
        log_delivery(args, "sent", "#{length(recipients)} SMS recipient(s)", nil)
        :ok

      {:error, reason} ->
        log_delivery(args, "failed", summarize_list(recipients), format_reason(reason))
        {:error, reason}
    end
  end

  defp escalation_payload(payload, nil), do: payload

  defp escalation_payload(payload, _downtime_window_id) do
    Map.put(payload, "title", "Nobody has acknowledged this outage yet. #{payload["title"]}")
  end

  defp deliver_emails([], _event_type, _payload), do: {:ok, 0}

  defp deliver_emails(recipients, event_type, payload) do
    from_name = DeliverySettings.email_from_name()
    from_addr = DeliverySettings.email_from_address()
    subject = build_email_subject(event_type, payload)
    body = build_email_body(event_type, payload)

    results =
      Enum.map(recipients, fn recipient ->
        new()
        |> to(recipient)
        |> from({from_name, from_addr})
        |> subject(subject)
        |> text_body(body)
        |> Ravner.Mailer.deliver()
      end)

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil -> {:ok, length(recipients)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp build_email_subject(event_type, payload) do
    target = payload["domain_name"] || payload["repository_name"] || "Ravner"
    "[Ravner] #{humanize_event(event_type)} — #{target}"
  end

  defp build_email_body(event_type, payload) do
    lines =
      [
        "Event: #{humanize_event(event_type)}",
        if(payload["domain_name"], do: "Domain: #{payload["domain_name"]}"),
        if(payload["repository_name"], do: "Repository: #{payload["repository_name"]}"),
        if(payload["cve_id"], do: "CVE: #{payload["cve_id"]}"),
        if(payload["days_remaining"], do: "Days Remaining: #{payload["days_remaining"]}"),
        if(payload["message"] || payload["title"],
          do: "Details: #{payload["message"] || payload["title"]}"
        ),
        if(payload["ravner_url"], do: "\nView in Ravner: #{payload["ravner_url"]}")
      ]
      |> Enum.reject(&is_nil/1)

    Enum.join(lines, "\n") <> "\n\n— Ravner Alerting"
  end

  defp build_sms_body(event_type, payload) do
    target = payload["domain_name"] || payload["repository_name"] || "Ravner"
    "[Ravner] #{humanize_event(event_type)}: #{target}"
  end

  defp humanize_event("uptime_down"), do: "Site down"
  defp humanize_event("uptime_recovered"), do: "Site back up"
  defp humanize_event("breach_finding"), do: "Leaked credentials"

  defp humanize_event(event_type) do
    event_type
    |> to_string()
    |> String.replace("_", " ")
    |> String.split(" ")
    |> Enum.map_join(" ", &String.capitalize/1)
  end

  defp log_delivery(args, status, summary, error_message) do
    DeliveryLogs.record(%{
      event_type: args["event_type"] || "unknown",
      channel: args["channel"] || "unknown",
      stage: args["stage"] || "initial",
      status: status,
      recipient_summary: summary,
      dedup_key: args["dedup_key"],
      error_message: error_message,
      domain_id: args["domain_id"],
      project_id: args["project_id"],
      sent_at: if(status == "sent", do: DateTime.utc_now(), else: nil)
    })
  end

  defp summarize_list(list) do
    list |> Enum.take(3) |> Enum.join(", ")
  end

  defp format_reason({:status, status, _body}), do: "HTTP #{status}"
  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason), do: inspect(reason)

  defp webhook_opts do
    case Application.get_env(:ravner, :webhook_req_options) do
      nil -> []
      req_opts -> [req_options: req_opts]
    end
  end

  defp telegram_opts do
    case Application.get_env(:ravner, :telegram_req_options) do
      nil -> []
      req_opts -> [req_options: req_opts]
    end
  end
end
