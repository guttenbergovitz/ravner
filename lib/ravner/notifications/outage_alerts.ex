defmodule Ravner.Notifications.OutageAlerts do
  @moduledoc """
  Sends the start and end of an outage through the notification rules `uptime_down` and
  `uptime_recovered`, next to the recipients of the uptime policies.

  The cooldown holds back a second alert for a site that goes down again shortly after it
  came back. Such an outage is looked at again when the cooldown has passed, so one that
  lasts is still announced and escalated.
  """

  require Logger

  alias Ravner.DeliverySettings
  alias Ravner.Domains.Domain
  alias Ravner.Notifications.{DeliveryLogs, Router, Rules}
  alias Ravner.Uptime.DowntimeWindow
  alias Ravner.Workers.UptimeNotificationWorker

  @type address :: {String.t(), String.t()}

  @doc """
  Routes the event and returns the addresses it reaches, as `{channel, address}`, so that
  a policy does not send them the same message again.
  """
  @spec route(String.t(), DowntimeWindow.t(), Domain.t()) :: [address()]
  def route(event, %DowntimeWindow{} = window, %Domain{} = domain) do
    event |> do_route(window, domain) |> reached()
  rescue
    # The policies must still send when the rules fail.
    error ->
      Logger.error("Outage alert not sent by rule: #{Exception.message(error)}")
      []
  end

  defp do_route("incident_open", window, domain) do
    title =
      "Not responding since #{time(window.started_at)}. " <>
        "Acknowledge the outage in Ravner if you are handling it."

    {:ok, result} =
      Router.route_event("uptime_down", context(window), payload(window, domain, title))

    if result.status == :cooldown_skipped, do: postpone(window)
    result
  end

  defp do_route("incident_resolved", window, domain) do
    if held_back?(window) do
      %{jobs: []}
    else
      title =
        "Responding again since #{time(window.ended_at)}, down since #{time(window.started_at)}."

      {:ok, result} =
        Router.route_event("uptime_recovered", context(window), payload(window, domain, title),
          include_business_owners: escalated?(window)
        )

      result
    end
  end

  defp do_route(_event, _window, _domain), do: %{jobs: []}

  defp context(window), do: %{domain_id: window.domain_id, downtime_window_id: window.id}

  defp payload(window, domain, title) do
    %{
      domain_id: domain.id,
      domain_name: domain.name,
      title: title,
      dedup_key: "uptime:#{domain.id}",
      ravner_url: "#{Ravner.endpoint_url()}/uptime/#{window.domain_id}"
    }
  end

  defp postpone(window) do
    minutes = Rules.get_rule_by_event_type("uptime_down").cooldown_minutes

    {:ok, _} =
      DeliveryLogs.record(%{
        event_type: "uptime_down",
        channel: "rule",
        status: "skipped",
        recipient_summary: "Down again within #{minutes} min; alert follows if it lasts",
        dedup_key: held_back_key(window),
        domain_id: window.domain_id
      })

    {:ok, _} =
      %{
        event: "incident_open",
        downtime_window_id: window.id,
        domain_id: window.domain_id,
        postponed: true
      }
      |> UptimeNotificationWorker.new(schedule_in: minutes * 60)
      |> Oban.insert()
  end

  defp held_back_key(window), do: "outage:#{window.id}:held_back"

  # Nobody was told about the outage, so its end is no news either.
  defp held_back?(window) do
    case DeliveryLogs.last(dedup_key: held_back_key(window)) do
      nil ->
        false

      held_back ->
        sent =
          DeliveryLogs.last(
            event_type: "uptime_down",
            domain_id: window.domain_id,
            status: "sent"
          )

        is_nil(sent) or sent.id < held_back.id
    end
  end

  defp escalated?(window) do
    case DeliveryLogs.last(
           event_type: "uptime_down",
           domain_id: window.domain_id,
           stage: "escalation",
           status: "sent"
         ) do
      nil -> false
      sent -> DateTime.compare(sent.inserted_at, window.started_at) != :lt
    end
  end

  defp reached(%{jobs: jobs}) do
    Enum.flat_map(jobs, fn
      %{args: %{"channel" => channel, "recipients" => recipients}} ->
        Enum.map(recipients, &{channel, &1})

      %{args: %{"channel" => channel}} when channel in ["slack", "teams", "discord"] ->
        [{"webhook", DeliverySettings.get("chatops_#{channel}_webhook_url")}]

      _ ->
        []
    end)
  end

  defp time(at), do: Calendar.strftime(at, "%Y-%m-%d %H:%M UTC")
end
