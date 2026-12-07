defmodule RavnerWeb.DashboardLive.Tabs do
  @moduledoc """
  Synergy-based tab components extracted from `RavnerWeb.DashboardLive.Index`:
  - `uptime_tab/1`
  - `security_tab/1`
  """

  use RavnerWeb, :html

  @doc "Renders a Synergy-styled loading skeleton while async dashboard data resolves."
  attr :label, :string, default: "Loading..."

  def loading_skeleton(assigns) do
    ~H"""
    <div class="space-y-6 animate-pulse" role="status" aria-label={@label}>
      <div class="grid grid-cols-2 md:grid-cols-4 gap-4">
        <div
          :for={_ <- 1..4}
          class="border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 p-5 space-y-3"
        >
          <div class="h-2.5 w-20 bg-neutral-200 dark:bg-neutral-700 rounded"></div>
          <div class="h-7 w-16 bg-neutral-100 dark:bg-neutral-700/70 rounded"></div>
        </div>
      </div>
      <div class="border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 p-8 space-y-4">
        <div class="h-3 w-40 bg-neutral-200 dark:bg-neutral-700 rounded"></div>
        <div class="h-24 w-full bg-neutral-100 dark:bg-neutral-700/50 rounded"></div>
      </div>
      <p class="text-2xs uppercase tracking-widest text-neutral-400 text-center">
        {@label}
      </p>
    </div>
    """
  end

  @doc "Renders the Dashboard Uptime & Alerts tab."
  attr :uptime_summary, :map, required: true

  def uptime_tab(assigns) do
    ~H"""
    <div class="space-y-8">
      <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-6">
        <.synergy_stat_card label="Monitored" value={@uptime_summary.monitored} />
        <.synergy_stat_card label="Currently Up" value={@uptime_summary.up} tone={:success} />
        <.synergy_stat_card label="Currently Down" value={@uptime_summary.down} tone={:danger} />
        <.synergy_stat_card
          label="Avg Uptime (30d)"
          value={"#{@uptime_summary.avg_uptime}%"}
          tone={if(@uptime_summary.avg_uptime >= 99.0, do: :success, else: :warning)}
        />
      </div>

      <.synergy_section_card title="Recent Incidents (7 days)">
        <:actions>
          <.link
            navigate={~p"/uptime"}
            class="text-3xs text-neutral-400 hover:text-neutral-600 uppercase tracking-widest transition-colors"
          >
            View all &rarr;
          </.link>
        </:actions>

        <%= if @uptime_summary.recent_incidents == [] do %>
          <.synergy_empty_state
            icon="hero-check-circle"
            title="No incidents in the last 7 days. All monitored services operational."
          />
        <% else %>
          <div class="divide-y divide-neutral-100 dark:divide-neutral-700">
            <div
              :for={incident <- @uptime_summary.recent_incidents}
              class="py-4 first:pt-0 last:pb-0"
            >
              <div class="flex items-center justify-between">
                <div class="flex items-center gap-3">
                  <span class="w-2 h-2 rounded-full bg-red-400 shrink-0"></span>
                  <.link
                    navigate={~p"/uptime/#{incident.domain_id}"}
                    class="text-sm font-medium hover:underline"
                  >
                    {incident.domain.name}
                  </.link>
                  <span class="text-xs text-neutral-400">
                    {Calendar.strftime(incident.started_at, "%b %d, %H:%M")}
                    <%= if incident.ended_at do %>
                      &rarr; {Calendar.strftime(incident.ended_at, "%H:%M")}
                    <% else %>
                      &rarr; <span class="text-red-500 font-medium">ongoing</span>
                    <% end %>
                  </span>
                </div>
                <span class="text-3xs text-neutral-500">
                  <%= if incident.duration_seconds do %>
                    {div(incident.duration_seconds, 60)} min
                  <% else %>
                    ongoing
                  <% end %>
                </span>
              </div>
            </div>
          </div>
        <% end %>
      </.synergy_section_card>

      <div class="text-center">
        <.link
          navigate={~p"/uptime"}
          class="inline-flex items-center gap-2 px-6 py-3 border border-neutral-200 text-xs font-medium uppercase tracking-widest hover:border-neutral-900 transition-colors dark:border-neutral-700 dark:hover:border-neutral-100"
        >
          <.icon name="hero-heart" class="w-4 h-4" /> Open Uptime Monitor
        </.link>
      </div>
    </div>
    """
  end

  @doc "Renders the Dashboard Security & Threat Posture tab."
  attr :security_summary, :map, required: true

  def security_tab(assigns) do
    ~H"""
    <div class="space-y-10">
      <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-6">
        <.synergy_stat_card
          label="Domains At Risk"
          value={@security_summary.domains_at_risk_count}
          tone={if(@security_summary.domains_at_risk_count > 0, do: :danger, else: :neutral)}
          hint={"out of #{@security_summary.scanned_domains_count} scanned domains"}
        />
        <.synergy_stat_card
          label="Critical CVEs & Flaws"
          value={@security_summary.critical}
          tone={if(@security_summary.critical > 0, do: :danger, else: :neutral)}
          hint="requires immediate remediation"
        />
        <.synergy_stat_card
          label="Exposed Secrets / Git"
          value={@security_summary.exposed_secrets_count}
          tone={if(@security_summary.exposed_secrets_count > 0, do: :warning, else: :neutral)}
          hint="leaked .env, .git/HEAD, api keys"
        />
        <.synergy_stat_card
          label="Breached Accounts"
          value={@security_summary.breach_findings_count}
          tone={if(@security_summary.breach_findings_count > 0, do: :accent, else: :neutral)}
          hint="compromised employee credentials"
        />
      </div>

      <.severity_distribution_card security_summary={@security_summary} />

      <div class="grid grid-cols-1 lg:grid-cols-12 gap-8">
        <div class="lg:col-span-7">
          <.vulnerable_domains_card security_summary={@security_summary} />
        </div>
        <div class="lg:col-span-5 space-y-6">
          <.recent_detections_card security_summary={@security_summary} />
          <.native_scanner_cta_card />
        </div>
      </div>
    </div>
    """
  end

  defp severity_distribution_card(assigns) do
    total_f = max(assigns.security_summary.total_findings, 1)

    assigns =
      assign(assigns,
        p_crit: assigns.security_summary.critical * 100.0 / total_f,
        p_high: assigns.security_summary.high * 100.0 / total_f,
        p_med: assigns.security_summary.medium * 100.0 / total_f,
        p_low: assigns.security_summary.low * 100.0 / total_f,
        p_info: assigns.security_summary.info * 100.0 / total_f
      )

    ~H"""
    <.synergy_section_card
      title="Portfolio Severity Distribution"
      subtitle={"#{@security_summary.total_findings} active findings across all scanned domains"}
    >
      <:actions>
        <div class="flex flex-wrap items-center gap-4 text-xs">
          <span
            :for={
              {label, count, color} <- [
                {"Critical", @security_summary.critical, "bg-red-500"},
                {"High", @security_summary.high, "bg-orange-500"},
                {"Medium", @security_summary.medium, "bg-amber-500"},
                {"Low", @security_summary.low, "bg-blue-500"},
                {"Info", @security_summary.info, "bg-neutral-400"}
              ]
            }
            class="inline-flex items-center gap-1.5"
          >
            <span class={["w-2 h-2 rounded-full", color]}></span>
            <span class="text-neutral-500 font-light">{label}:</span>
            <strong class="font-medium text-neutral-900 dark:text-neutral-100">{count}</strong>
          </span>
        </div>
      </:actions>

      <div class="w-full h-3 bg-neutral-100 dark:bg-neutral-700 rounded-full overflow-hidden flex">
        <%= if @security_summary.total_findings == 0 do %>
          <div class="w-full h-full bg-neutral-200 dark:bg-neutral-600"></div>
        <% else %>
          <div
            :if={@security_summary.critical > 0}
            style={"width: #{@p_crit}%"}
            class="h-full bg-red-500"
            title={"Critical: #{@security_summary.critical}"}
          />
          <div
            :if={@security_summary.high > 0}
            style={"width: #{@p_high}%"}
            class="h-full bg-orange-500"
            title={"High: #{@security_summary.high}"}
          />
          <div
            :if={@security_summary.medium > 0}
            style={"width: #{@p_med}%"}
            class="h-full bg-amber-500"
            title={"Medium: #{@security_summary.medium}"}
          />
          <div
            :if={@security_summary.low > 0}
            style={"width: #{@p_low}%"}
            class="h-full bg-blue-500"
            title={"Low: #{@security_summary.low}"}
          />
          <div
            :if={@security_summary.info > 0}
            style={"width: #{@p_info}%"}
            class="h-full bg-neutral-400"
            title={"Info: #{@security_summary.info}"}
          />
        <% end %>
      </div>
    </.synergy_section_card>
    """
  end

  defp vulnerable_domains_card(assigns) do
    ~H"""
    <.synergy_section_card
      title="Priority Remediation: Vulnerable Domains"
      subtitle="Domains ranked by critical and high severity findings"
    >
      <:actions>
        <.link
          navigate={~p"/domains"}
          class="text-3xs uppercase tracking-widest text-neutral-400 hover:text-neutral-900 dark:hover:text-neutral-100 transition-colors flex items-center gap-1"
        >
          View directory &rarr;
        </.link>
      </:actions>

      <%= if @security_summary.top_vulnerable_domains == [] do %>
        <.synergy_empty_state
          icon="hero-shield-check"
          title="No active vulnerabilities detected!"
          description="All scanned domains have zero critical or high findings, or scans have not yet been executed across the portfolio."
        >
          <:actions>
            <.link
              navigate={~p"/domains"}
              class="btn-line !text-3xs !px-4 !py-2 inline-flex items-center gap-2"
            >
              <.icon name="hero-bolt" class="w-3.5 h-3.5" /> Run Bulk Security Scan
            </.link>
          </:actions>
        </.synergy_empty_state>
      <% else %>
        <div class="overflow-x-auto">
          <table class="w-full text-left text-xs">
            <thead>
              <tr class="border-b border-neutral-100 dark:border-neutral-700 text-3xs font-normal uppercase tracking-wider text-neutral-400">
                <th class="pb-3">Domain</th>
                <th class="pb-3 text-center">Critical</th>
                <th class="pb-3 text-center">High</th>
                <th class="pb-3 text-center">Medium</th>
                <th class="pb-3 text-right">Report</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-neutral-100 dark:divide-neutral-700">
              <tr
                :for={d <- @security_summary.top_vulnerable_domains}
                class="hover:bg-neutral-50/70 dark:hover:bg-neutral-700/50 transition-colors"
              >
                <td class="py-3 font-mono font-medium text-neutral-900 dark:text-neutral-100">
                  <.link navigate={~p"/domains/#{d.domain_id}/security"} class="hover:underline">
                    {d.domain_name}
                  </.link>
                </td>
                <td class="py-3 text-center">
                  <%= if d.critical_count > 0 do %>
                    <.synergy_badge tone={:danger}>{d.critical_count}</.synergy_badge>
                  <% else %>
                    <span class="text-neutral-300 dark:text-neutral-600">-</span>
                  <% end %>
                </td>
                <td class="py-3 text-center">
                  <%= if d.high_count > 0 do %>
                    <.synergy_badge tone={:warning}>{d.high_count}</.synergy_badge>
                  <% else %>
                    <span class="text-neutral-300 dark:text-neutral-600">-</span>
                  <% end %>
                </td>
                <td class="py-3 text-center">
                  <%= if d.medium_count > 0 do %>
                    <.synergy_badge tone={:warning}>{d.medium_count}</.synergy_badge>
                  <% else %>
                    <span class="text-neutral-300 dark:text-neutral-600">-</span>
                  <% end %>
                </td>
                <td class="py-3 text-right">
                  <.link
                    navigate={~p"/domains/#{d.domain_id}/security"}
                    class="inline-flex items-center gap-1 text-3xs uppercase tracking-wider text-neutral-600 hover:text-neutral-900 dark:text-neutral-300 dark:hover:text-white"
                  >
                    View <.icon name="hero-arrow-right" class="w-3 h-3" />
                  </.link>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      <% end %>

      <div class="mt-6 pt-4 border-t border-neutral-100 dark:border-neutral-700 flex items-center justify-between text-xs text-neutral-400">
        <span>Showing top vulnerable domains by weighted severity</span>
        <.link navigate={~p"/domains"} class="hover:underline text-2xs">
          Batch scanning available on Domain Directory &rarr;
        </.link>
      </div>
    </.synergy_section_card>
    """
  end

  defp recent_detections_card(assigns) do
    ~H"""
    <.synergy_section_card title="Recent Threat Detections">
      <%= if @security_summary.recent_critical_findings == [] do %>
        <div class="py-10 text-center text-xs text-neutral-400 font-light">
          No critical or high severity findings recorded recently.
        </div>
      <% else %>
        <div class="divide-y divide-neutral-100 dark:divide-neutral-700">
          <div
            :for={f <- @security_summary.recent_critical_findings}
            class="py-3 first:pt-0 last:pb-0"
          >
            <div class="flex items-start justify-between gap-2 mb-1">
              <.synergy_badge tone={if(f.severity == "critical", do: :danger, else: :warning)}>
                {f.severity}
              </.synergy_badge>
              <span class="text-3xs text-neutral-400 font-mono truncate">{f.target}</span>
            </div>
            <h4 class="text-xs font-medium text-neutral-900 dark:text-neutral-100 line-clamp-2">
              {f.title}
            </h4>
            <div class="mt-1 flex items-center justify-between text-3xs text-neutral-400">
              <.link
                navigate={~p"/domains/#{f.domain_id}/security"}
                class="hover:underline font-mono text-neutral-600 dark:text-neutral-300"
              >
                {f.domain_name}
              </.link>
              <span>{Calendar.strftime(f.inserted_at, "%b %d, %H:%M")}</span>
            </div>
          </div>
        </div>
      <% end %>
    </.synergy_section_card>
    """
  end

  defp native_scanner_cta_card(assigns) do
    ~H"""
    <div class="border border-neutral-200 bg-neutral-50/50 p-6 dark:border-neutral-700 dark:bg-neutral-800/50">
      <div class="flex items-center gap-3 mb-3">
        <div class="p-2 bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900 rounded-sm">
          <.icon name="hero-bolt" class="w-4 h-4" />
        </div>
        <div>
          <h4 class="text-xs font-semibold uppercase tracking-wider text-neutral-900 dark:text-neutral-100">
            On-Demand Native Scanner
          </h4>
          <p class="text-3xs text-neutral-400">In-process BEAM lightweight audit</p>
        </div>
      </div>
      <p class="text-xs text-neutral-600 dark:text-neutral-300 font-light mb-4">
        Runs 35+ targeted vulnerability probes, SSL/TLS 1.0 & 1.1 handshake tests, HTTP security headers analysis, and port checks without external dependencies.
      </p>
      <.link
        navigate={~p"/domains"}
        class="btn-line-filled w-full !text-xs !py-2.5 inline-flex items-center justify-center gap-2"
      >
        Go to Domains for Bulk Scan <.icon name="hero-arrow-right" class="w-3.5 h-3.5" />
      </.link>
    </div>
    """
  end
end
