defmodule RavnerWeb.DashboardLive.Index do
  use RavnerWeb, :live_view

  alias Ravner.Domains
  alias Ravner.Domains.DriftDetector
  alias Ravner.Inventory
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.AliasCheck
  alias Ravner.Uptime
  alias RavnerWeb.DashboardLive.Tabs

  @impl true
  def mount(_params, _session, socket) do
    scope_opts = portfolio_scope_opts(socket.assigns.current_scope)

    {:ok,
     socket
     |> assign(:page_title, "Ravner")
     |> assign(:current_tab, "risks")
     |> assign(:include_under_review, false)
     |> assign(:scope_form, scope_form(false))
     |> assign(:uptime_summary, nil)
     |> assign_async(:dashboard, fn ->
       {:ok, %{dashboard: build_dashboard_data(false, scope_opts)}}
     end)
     |> assign_async(:security_summary, fn ->
       {:ok, %{security_summary: build_security_summary(false, scope_opts)}}
     end)}
  end

  @impl true
  def handle_params(_params, _url, socket) do
    {:noreply, assign(socket, :detail_popup, nil)}
  end

  @impl true
  def handle_event("select_tab", %{"tab" => tab}, socket) do
    socket =
      socket
      |> assign(:current_tab, tab)
      |> maybe_load_uptime_summary(tab)

    {:noreply, socket}
  end

  def handle_event("toggle_scope", %{"dashboard" => params}, socket) do
    include_under_review? = params["include_under_review"] == "true"
    scope_opts = portfolio_scope_opts(socket.assigns.current_scope)

    socket =
      socket
      |> assign(:include_under_review, include_under_review?)
      |> assign(:scope_form, scope_form(include_under_review?))
      |> assign_async(:dashboard, fn ->
        {:ok, %{dashboard: build_dashboard_data(include_under_review?, scope_opts)}}
      end)
      |> assign_async(:security_summary, fn ->
        {:ok, %{security_summary: build_security_summary(include_under_review?, scope_opts)}}
      end)
      |> maybe_refresh_uptime_summary(include_under_review?, scope_opts)

    {:noreply, socket}
  end

  @impl true
  def handle_event("show_detail", %{"section" => section}, socket) do
    {:noreply, assign(socket, :detail_popup, section)}
  end

  @impl true
  def handle_event("close_detail", _, socket) do
    {:noreply, assign(socket, :detail_popup, nil)}
  end

  @impl true
  def handle_event("ack_drift", %{"id" => id}, socket) do
    user_id = socket.assigns.current_scope.user.id
    include_under_review? = socket.assigns.include_under_review
    scope_opts = portfolio_scope_opts(socket.assigns.current_scope)
    _ = DriftDetector.acknowledge(id, user_id)

    {:noreply,
     socket
     |> assign_async(:dashboard, fn ->
       {:ok, %{dashboard: build_dashboard_data(include_under_review?, scope_opts)}}
     end)}
  end

  defp maybe_load_uptime_summary(socket, "uptime") when is_nil(socket.assigns.uptime_summary) do
    include_under_review? = socket.assigns.include_under_review
    scope_opts = portfolio_scope_opts(socket.assigns.current_scope)

    assign_async(socket, :uptime_summary, fn ->
      {:ok, %{uptime_summary: build_uptime_summary(include_under_review?, scope_opts)}}
    end)
  end

  defp maybe_load_uptime_summary(socket, _tab), do: socket

  defp maybe_refresh_uptime_summary(
         %{assigns: %{uptime_summary: nil}} = socket,
         _include?,
         _opts
       ),
       do: socket

  defp maybe_refresh_uptime_summary(socket, include_under_review?, scope_opts) do
    assign_async(socket, :uptime_summary, fn ->
      {:ok, %{uptime_summary: build_uptime_summary(include_under_review?, scope_opts)}}
    end)
  end

  defp scope_form(include_under_review?) do
    to_form(%{"include_under_review" => include_under_review?}, as: :dashboard)
  end

  defp lifecycle_states(include_under_review?),
    do: Domains.dashboard_lifecycle_states(include_under_review?)

  defp security_lifecycle_states(include_under_review?),
    do: Domains.dashboard_scannable_lifecycle_states(include_under_review?)

  defp build_security_summary(include_under_review?, scope_opts) do
    [lifecycle_states: security_lifecycle_states(include_under_review?)]
    |> Kernel.++(scope_opts)
    |> SecurityScans.portfolio_security_summary()
    |> Map.put(:forgotten_aliases, AliasCheck.open_problems(scope_opts))
  end

  defp build_dashboard_data(include_under_review?, scope_opts) do
    lifecycle_states = lifecycle_states(include_under_review?)
    stats = Domains.dashboard_stats([lifecycle_states: lifecycle_states] ++ scope_opts)

    triage_summary =
      Inventory.triage_summary(
        [
          lifecycle_states: lifecycle_states,
          application_lifecycle_states: application_lifecycle_states(include_under_review?)
        ] ++ scope_opts
      )

    monitored_domains =
      Uptime.list_monitored_domains([lifecycle_states: lifecycle_states] ++ scope_opts)

    active_outages = Enum.filter(monitored_domains, &(&1.is_up == false))
    app_lifecycle_states = application_lifecycle_states(include_under_review?)

    active_applications =
      Inventory.list_applications(scope_opts ++ [lifecycle_states: app_lifecycle_states])
      |> Enum.filter(&(&1.lifecycle_state in app_lifecycle_states))

    critical_apps =
      active_applications
      |> Enum.filter(&(&1.criticality in ["mission_critical", "tier_1"]))
      |> Enum.sort_by(fn app ->
        {if(app.criticality == "mission_critical", do: 0, else: 1),
         if(is_nil(app.technical_owner_id), do: 0, else: 1), app.name}
      end)
      |> Enum.take(6)

    all_critical_apps =
      Enum.filter(active_applications, &(&1.criticality in ["mission_critical", "tier_1"]))

    critical_apps_missing_owner = Enum.count(all_critical_apps, &is_nil(&1.technical_owner_id))

    drift_events =
      DriftDetector.list_unacknowledged(6, [lifecycle_states: lifecycle_states] ++ scope_opts)

    top_subs_max =
      case stats.top_by_subs do
        [{_, max} | _] -> max
        _ -> 1
      end

    %{
      stats: stats,
      triage_summary: triage_summary,
      active_outages: active_outages,
      active_outages_count: length(active_outages),
      monitored_domains_count: length(monitored_domains),
      critical_apps: critical_apps,
      critical_apps_count: length(all_critical_apps),
      critical_apps_missing_owner: critical_apps_missing_owner,
      active_applications_count: length(active_applications),
      mission_critical_apps_count:
        Enum.count(active_applications, &(&1.criticality == "mission_critical")),
      tier_one_apps_count: Enum.count(active_applications, &(&1.criticality == "tier_1")),
      other_apps_count:
        Enum.count(active_applications, &(&1.criticality not in ["mission_critical", "tier_1"])),
      drift_events: drift_events,
      priority_items: build_priority_items(stats.ssl_alerts, active_outages, all_critical_apps),
      refreshed_at: DateTime.utc_now(),
      http_chart: build_http_chart(stats.http),
      scan_chart: build_scan_chart(stats.scan),
      top_subs_max: top_subs_max
    }
  end

  defp application_lifecycle_states(include_under_review?) do
    if include_under_review? do
      ["active", "priority", "under_review"]
    else
      ["active", "priority"]
    end
  end

  defp build_priority_items(ssl_alerts, active_outages, critical_apps) do
    ssl_items =
      Enum.map(ssl_alerts, fn alert ->
        %{
          title: "Certificate needs attention",
          detail: alert.name,
          href: "/domains/#{alert.id}",
          tone: :warning
        }
      end)

    outage_items =
      Enum.map(active_outages, fn monitor ->
        %{
          title: "Service currently unavailable",
          detail: monitor.domain.name,
          href: "/uptime/#{monitor.domain_id}",
          tone: :danger
        }
      end)

    owner_items =
      critical_apps
      |> Enum.filter(&is_nil(&1.technical_owner_id))
      |> Enum.map(fn app ->
        %{
          title: "Technical owner not assigned",
          detail: app.name,
          href: "/ownership/applications/#{app.id}",
          tone: :neutral
        }
      end)

    (outage_items ++ ssl_items ++ owner_items)
    |> Enum.take(5)
  end

  defp build_http_chart(http) do
    data = [
      %{label: "200 OK", value: http.http_200, tone: :neutral},
      %{label: "3xx redirect", value: http.http_3xx, tone: :neutral},
      %{label: "4xx/5xx", value: http.http_4xx_5xx, tone: :warning},
      %{label: "not scanned", value: http.http_unscanned, tone: :neutral}
    ]

    build_bar_chart_data(data)
  end

  defp build_scan_chart(scan) do
    data = [
      %{label: "this week", value: scan.this_week, tone: :neutral},
      %{label: "this month", value: scan.this_month, tone: :neutral},
      %{label: "older", value: scan.older, tone: :neutral},
      %{label: "never", value: scan.never, tone: :neutral}
    ]

    build_bar_chart_data(data)
  end

  defp build_bar_chart_data(data) do
    total = Enum.sum(Enum.map(data, & &1.value))

    Enum.map(data, fn row ->
      percentage = if total > 0, do: row.value * 100 / total, else: 0
      Map.put(row, :percentage, percentage)
    end)
  end

  defp build_uptime_summary(include_under_review?, scope_opts) do
    monitors =
      Uptime.list_monitored_domains(
        [lifecycle_states: lifecycle_states(include_under_review?)] ++ scope_opts
      )

    now = DateTime.utc_now()
    thirty_days_ago = DateTime.add(now, -30, :day)

    monitored_count = length(monitors)

    up_count = Enum.count(monitors, fn m -> m.is_up == true end)
    down_count = Enum.count(monitors, fn m -> m.is_up == false end)

    # Recent incidents (last 7 days)
    week_ago = DateTime.add(now, -7, :day)

    recent_incidents =
      monitors
      |> Enum.flat_map(fn m ->
        Uptime.downtime_windows(m.domain_id, week_ago, now)
        |> Enum.map(fn w -> Map.put(w, :domain, m.domain) end)
      end)
      |> Enum.sort_by(& &1.started_at, {:desc, DateTime})
      |> Enum.take(5)

    avg_uptime =
      if monitored_count > 0 do
        monitors
        |> Enum.map(fn m -> Uptime.uptime_percent(m.domain_id, thirty_days_ago, now) end)
        |> Enum.sum()
        |> Kernel./(monitored_count)
        |> Float.round(2)
      else
        100.0
      end

    %{
      monitored: monitored_count,
      up: up_count,
      down: down_count,
      avg_uptime: avg_uptime,
      recent_incidents: recent_incidents
    }
  end

  defp portfolio_scope_opts(%{global?: true}), do: []

  defp portfolio_scope_opts(scope) do
    [
      domain_ids: scope.domain_ids || [],
      project_ids: scope.project_ids || [],
      technical_owner_id: scope.person && scope.person.id
    ]
  end
end
