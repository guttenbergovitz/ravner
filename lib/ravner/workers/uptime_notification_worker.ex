defmodule Ravner.Workers.UptimeNotificationWorker do
  @moduledoc """
  Oban worker that delivers uptime notifications for a downtime event: first through the
  notification rules, then to the policy recipients the rules did not reach.
  """
  use Oban.Worker, queue: :default, max_attempts: 3

  alias Ravner.Domains
  alias Ravner.Notifications.OutageAlerts
  alias Ravner.Repo
  alias Ravner.Uptime
  alias Ravner.Uptime.DowntimeWindow
  alias Ravner.Uptime.Notifications

  @impl Oban.Worker
  def perform(%Oban.Job{
        args:
          %{"event" => event, "downtime_window_id" => window_id, "domain_id" => domain_id} = args
      }) do
    # A postponed alert is pointless once the outage is over or somebody took it on.
    if args["postponed"] && Uptime.downtime_window_acknowledged?(window_id) do
      :ok
    else
      deliver(event, Repo.get!(DowntimeWindow, window_id), Domains.get_domain!(domain_id))
    end
  end

  defp deliver(event, window, domain) do
    reached = OutageAlerts.route(event, window, domain)

    for recipient <- Notifications.resolve_recipients(domain.id) do
      Notifications.deliver_to_recipient(recipient, event, window,
        domain_name: domain.name,
        reached: reached
      )
    end

    :ok
  end
end
