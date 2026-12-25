defmodule RavnerWeb.LandingLive.Index do
  use RavnerWeb, :live_view

  alias Ravner.Domains
  alias Ravner.Domains.DriftDetector
  alias Ravner.Governance.RiskSnapshots
  alias Ravner.Inventory
  alias Ravner.SecurityScans
  alias Ravner.Uptime

  @impl true
  def mount(_params, _session, socket) do
    if authenticated?(socket) do
      {:ok,
       socket |> assign_pulse() |> assign(:risk_trend, risk_trend(socket.assigns.current_scope))}
    else
      {:ok, assign(socket, :page_title, "Ravner")}
    end
  end

  @impl true
  def handle_params(_params, _url, socket) do
    {:noreply, assign(socket, :detail_popup, nil)}
  end

  @impl true
  def handle_event("show_detail", %{"section" => section}, socket) do
    {:noreply, assign(socket, :detail_popup, section)}
  end

  @impl true
  def handle_event("close_detail", _, socket) do
    {:noreply, assign(socket, :detail_popup, nil)}
  end

  def handle_event("toggle_scope", %{"landing" => params}, socket) do
    include_under_review? = params["include_under_review"] == "true"

    {:noreply,
     socket
     |> assign(:include_under_review, include_under_review?)
     |> assign(:scope_form, scope_form(include_under_review?))
     |> assign_pulse(include_under_review?)}
  end

  # --- Private ---

  defp authenticated?(socket) do
    socket.assigns[:current_scope] && socket.assigns.current_scope.user
  end

  # Portfolio-wide composite risk history (ADR 0021), last 30 daily snapshots.
  # Snapshots are portfolio-wide aggregates, not per scope. Show the trend only
  # when the user can see the whole portfolio; scoped users get no global numbers.
  defp risk_trend(%{global?: true}), do: build_risk_trend(true)
  defp risk_trend(_scope), do: build_risk_trend(false)

  defp build_risk_trend(false), do: %{available?: false, count: 0}

  defp build_risk_trend(true) do
    snaps = RiskSnapshots.list_recent_snapshots(30)
    delta = RiskSnapshots.score_delta(snaps)

    {delta_tone, delta_label} =
      cond do
        is_nil(delta) -> {:neutral, "No change yet"}
        delta < 0 -> {:success, "#{delta} vs 30 days ago"}
        delta > 0 -> {:danger, "+#{delta} vs 30 days ago"}
        true -> {:neutral, "No change vs 30 days ago"}
      end

    %{
      available?: true,
      count: length(snaps),
      values: Enum.map(snaps, & &1.composite_risk_score),
      current: snaps |> List.last() |> then(&(&1 && &1.composite_risk_score)),
      delta_tone: delta_tone,
      delta_label: delta_label
    }
  end

  defp assign_pulse(socket, include_under_review? \\ false) do
    lifecycle_states = Domains.dashboard_lifecycle_states(include_under_review?)
    scope = socket.assigns.current_scope
    user = scope.user
    scope_opts = portfolio_scope_opts(scope)
    domain_ids = Keyword.get(scope_opts, :domain_ids)
    stats = Domains.dashboard_stats([lifecycle_states: lifecycle_states] ++ scope_opts)

    app_states =
      if include_under_review?,
        do: ["priority", "active", "under_review"],
        else: ["priority", "active"]

    applications =
      Inventory.list_applications(scope_opts ++ [lifecycle_states: app_states])
      |> Enum.filter(&(&1.lifecycle_state in app_states))

    critical_apps = Enum.filter(applications, &(&1.criticality in ["mission_critical", "tier_1"]))

    %{
      a11y_scanned: a11y_scanned,
      a11y_compliant: a11y_compliant
    } =
      Domains.landing_pulse_counts(
        Domains.dashboard_scannable_lifecycle_states(include_under_review?),
        scope_opts
      )

    # Uptime summary
    monitors = Uptime.list_monitored_domains([lifecycle_states: lifecycle_states] ++ scope_opts)
    now = DateTime.utc_now()
    thirty_days_ago = DateTime.add(now, -30, :day)
    week_ago = DateTime.add(now, -7, :day)

    monitored_count = length(monitors)
    up_count = Enum.count(monitors, fn m -> m.is_up == true end)
    down_count = Enum.count(monitors, fn m -> m.is_up == false end)

    avg_uptime =
      if monitored_count > 0 do
        monitors
        |> Enum.map(fn m -> Ravner.Uptime.uptime_percent(m.domain_id, thirty_days_ago, now) end)
        |> Enum.sum()
        |> Kernel./(monitored_count)
        |> Float.round(1)
      else
        nil
      end

    recent_incidents =
      monitors
      |> Enum.flat_map(fn m ->
        Ravner.Uptime.downtime_windows(m.domain_id, week_ago, now)
        |> Enum.map(fn w -> Map.put(w, :domain, m.domain) end)
      end)
      |> Enum.sort_by(& &1.started_at, {:desc, DateTime})
      |> Enum.take(3)

    outages = monitors |> Enum.filter(&(&1.is_up == false)) |> Enum.take(5)

    security =
      SecurityScans.portfolio_security_summary(
        [lifecycle_states: Domains.dashboard_scannable_lifecycle_states(include_under_review?)] ++
          scope_opts
      )

    # Same canonical set the portfolio, compliance and domain views use.
    security_findings = security.critical + security.high

    drift =
      DriftDetector.list_unacknowledged(5, [lifecycle_states: lifecycle_states] ++ scope_opts)

    actions =
      Enum.map(outages, fn monitor ->
        %{
          title: "Service unavailable",
          detail: monitor.domain.name,
          href: "/uptime/#{monitor.domain_id}",
          priority: 0
        }
      end) ++
        Enum.map(Enum.take(stats.ssl_alerts, 5), fn alert ->
          %{
            title: "SSL certificate renewal",
            detail: "#{alert.name} · #{alert.days_remaining} days",
            href: "/domains/#{alert.id}",
            priority: 1
          }
        end) ++
        Enum.map(Enum.take(security.recent_critical_findings, 5), fn finding ->
          %{
            title: "Critical security finding",
            detail: finding.title || finding.target,
            href:
              if(finding.domain_id,
                do: "/domains/#{finding.domain_id}",
                else: "/ownership/projects/#{finding.project_id}?tab=repositories"
              ),
            priority: 2
          }
        end) ++
        Enum.map(
          Enum.filter(critical_apps, &is_nil(&1.technical_owner_id)) |> Enum.take(5),
          fn app ->
            %{
              title: "Assign a technical owner",
              detail: app.name,
              href: "/ownership/applications/#{app.id}",
              priority: 3
            }
          end
        ) ++
        Enum.map(drift, fn event ->
          %{
            title: "Review domain change",
            detail: event.domain.name,
            href: "/domains/#{event.domain_id}",
            priority: 4
          }
        end)

    actions =
      actions
      |> Enum.sort_by(& &1.priority)
      |> Enum.take(8)

    scope_label =
      if scope.global? do
        "Full portfolio"
      else
        "Assigned portfolio · #{length(scope.project_ids || [])} projects · #{length(domain_ids || [])} domains"
      end

    socket
    |> assign(:page_title, "Ravner")
    |> assign(:include_under_review, include_under_review?)
    |> assign(:scope_form, scope_form(include_under_review?))
    |> assign(:user_name, user.name || user.email)
    |> assign(:scope_label, scope_label)
    |> assign(:actions, actions)
    |> assign(:pulse, %{
      total_domains: stats.total,
      total_apex: stats.total_apex,
      active_applications: length(applications),
      mission_critical_apps: Enum.count(applications, &(&1.criticality == "mission_critical")),
      tier_one_apps: Enum.count(applications, &(&1.criticality == "tier_1")),
      critical_apps_missing_owner: Enum.count(critical_apps, &is_nil(&1.technical_owner_id)),
      http_200: stats.http.http_200,
      http_errors: stats.http.http_4xx_5xx,
      http_total: stats.http.http_200 + stats.http.http_3xx + stats.http.http_4xx_5xx,
      ssl_expiring: stats.ssl.expired + stats.ssl.soon_7d,
      ssl_healthy: max(0, stats.ssl.total - stats.ssl.expired - stats.ssl.soon_7d),
      ssl_total: stats.ssl.total,
      a11y_scanned: a11y_scanned,
      a11y_compliant: a11y_compliant,
      security_findings: security_findings,
      governance_gaps: stats.governance.missing_project + stats.governance.missing_pm,
      monitored_count: monitored_count,
      up_count: up_count,
      down_count: down_count,
      monitors_down: outages,
      avg_uptime: avg_uptime,
      recent_incidents: recent_incidents
    })
  end

  defp portfolio_scope_opts(%{global?: true}), do: []

  defp portfolio_scope_opts(scope) do
    [
      domain_ids: scope.domain_ids || [],
      project_ids: scope.project_ids || [],
      technical_owner_id: scope.person && scope.person.id
    ]
  end

  defp scope_form(include_under_review?) do
    to_form(%{"include_under_review" => include_under_review?}, as: :landing)
  end
end
