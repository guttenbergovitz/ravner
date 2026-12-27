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
          class="card-line p-5 space-y-3"
        >
          <div class="h-2.5 w-20 bg-(--surface-muted) rounded"></div>
          <div class="h-7 w-16 bg-(--surface-muted) rounded"></div>
        </div>
      </div>
      <div class="card-line p-8 space-y-4">
        <div class="h-3 w-40 bg-(--surface-muted) rounded"></div>
        <div class="h-24 w-full bg-(--surface-muted) rounded"></div>
      </div>
      <p class="text-2xs text-(--muted) text-center">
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
            class="text-xs text-(--muted) hover:text-(--muted) transition-colors"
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
          <div class="divide-y divide-(--border)">
            <div
              :for={incident <- @uptime_summary.recent_incidents}
              class="py-4 first:pt-0 last:pb-0"
            >
              <div class="flex items-center justify-between">
                <div class="flex items-center gap-3">
                  <span class="w-2 h-2 rounded-full bg-(--danger) shrink-0"></span>
                  <.link
                    navigate={~p"/uptime/#{incident.domain_id}"}
                    class="text-sm font-medium hover:underline"
                  >
                    {incident.domain.name}
                  </.link>
                  <span class="text-xs text-(--muted)">
                    {Calendar.strftime(incident.started_at, "%b %d, %H:%M")}
                    <%= if incident.ended_at do %>
                      &rarr; {Calendar.strftime(incident.ended_at, "%H:%M")}
                    <% else %>
                      &rarr; <span class="text-(--danger) font-medium">ongoing</span>
                    <% end %>
                  </span>
                </div>
                <span class="text-xs text-(--muted)">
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
          class="inline-flex items-center gap-2 px-6 py-3 border border-(--border) text-xs font-medium hover:border-(--border-strong) transition-colors rounded-lg"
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

      <.forgotten_aliases_card
        :if={@security_summary.forgotten_aliases != []}
        aliases={@security_summary.forgotten_aliases}
      />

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
                {"Critical", @security_summary.critical, "bg-(--danger)"},
                {"High", @security_summary.high, "bg-(--warning)"},
                {"Medium", @security_summary.medium, "bg-(--warning)"},
                {"Low", @security_summary.low, "bg-(--info)"},
                {"Info", @security_summary.info, "bg-(--surface-muted)"}
              ]
            }
            class="inline-flex items-center gap-1.5"
          >
            <span class={["w-2 h-2 rounded-full", color]}></span>
            <span class="text-(--muted) font-normal">{label}:</span>
            <strong class="font-medium text-(--text-strong)">{count}</strong>
          </span>
        </div>
      </:actions>

      <RavnerWeb.DS.stacked_bar
        label="Findings by severity"
        segments={[
          %{value: @security_summary.critical, tone: :danger, label: "Critical"},
          %{value: @security_summary.high, tone: :warning, label: "High"},
          %{value: @security_summary.medium, tone: :warning, label: "Medium"},
          %{value: @security_summary.low, tone: :info, label: "Low"},
          %{value: @security_summary.info, tone: :muted, label: "Info"}
        ]}
      />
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
          class="text-xs text-(--muted) hover:text-(--text-strong) transition-colors flex items-center gap-1"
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
              class="btn-line btn-sm inline-flex items-center gap-2"
            >
              <.icon name="hero-bolt" class="w-3.5 h-3.5" /> Run Bulk Security Scan
            </.link>
          </:actions>
        </.synergy_empty_state>
      <% else %>
        <div class="overflow-x-auto">
          <table class="w-full text-left text-xs">
            <thead>
              <tr class="border-b border-(--border) text-xs font-normal text-(--muted)">
                <th class="pb-3">Domain</th>
                <th class="pb-3 text-center">Critical</th>
                <th class="pb-3 text-center">High</th>
                <th class="pb-3 text-center">Medium</th>
                <th class="pb-3 text-right">Report</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-(--border)">
              <tr
                :for={d <- @security_summary.top_vulnerable_domains}
                class="hover:bg-(--surface-muted) transition-colors"
              >
                <td class="py-3 font-mono font-medium text-(--text-strong)">
                  <.link navigate={~p"/domains/#{d.domain_id}/security"} class="hover:underline">
                    {d.domain_name}
                  </.link>
                </td>
                <td class="py-3 text-center">
                  <%= if d.critical_count > 0 do %>
                    <.synergy_badge tone={:danger}>{d.critical_count}</.synergy_badge>
                  <% else %>
                    <span class="text-(--muted)">-</span>
                  <% end %>
                </td>
                <td class="py-3 text-center">
                  <%= if d.high_count > 0 do %>
                    <.synergy_badge tone={:warning}>{d.high_count}</.synergy_badge>
                  <% else %>
                    <span class="text-(--muted)">-</span>
                  <% end %>
                </td>
                <td class="py-3 text-center">
                  <%= if d.medium_count > 0 do %>
                    <.synergy_badge tone={:warning}>{d.medium_count}</.synergy_badge>
                  <% else %>
                    <span class="text-(--muted)">-</span>
                  <% end %>
                </td>
                <td class="py-3 text-right">
                  <.link
                    navigate={~p"/domains/#{d.domain_id}/security"}
                    class="inline-flex items-center gap-1 text-xs text-(--muted) hover:text-(--text-strong)"
                  >
                    View <.icon name="hero-arrow-right" class="w-3 h-3" />
                  </.link>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      <% end %>

      <div class="mt-6 pt-4 border-t border-(--border) flex items-center justify-between text-xs text-(--muted)">
        <span>Showing top vulnerable domains by weighted severity</span>
        <.link navigate={~p"/domains"} class="hover:underline text-2xs">
          Batch scanning available on Domain Directory &rarr;
        </.link>
      </div>
    </.synergy_section_card>
    """
  end

  # Not part of the totals above, which cover only domains with security scans.
  defp forgotten_aliases_card(assigns) do
    ~H"""
    <.synergy_section_card title="Forgotten DNS aliases">
      <p class="mb-4 text-xs text-(--muted)">
        Archived domains, placeholders and redirects whose DNS record still leads to something that is gone. They are not counted in the numbers above.
      </p>
      <ul id="forgotten-aliases" class="max-h-96 divide-y divide-(--border) overflow-y-auto">
        <li :for={a <- @aliases} class="flex flex-wrap items-center justify-between gap-3 py-3">
          <div class="flex flex-wrap items-center gap-3">
            <.synergy_badge tone={if(a.severity == "low", do: :neutral, else: :warning)}>
              {a.severity}
            </.synergy_badge>
            <.link
              navigate={~p"/domains/#{a.domain_id}"}
              class="font-mono text-xs font-medium text-(--text-strong) hover:underline"
            >
              {a.domain_name}
            </.link>
            <span class="text-xs text-(--muted)">{a.title}</span>
          </div>
          <span class="text-xs text-(--muted)">
            {a.lifecycle_state |> to_string() |> String.replace("_", " ")}, seen since {Calendar.strftime(
              a.first_seen_at,
              "%d %b %Y"
            )}
          </span>
        </li>
      </ul>
    </.synergy_section_card>
    """
  end

  defp recent_detections_card(assigns) do
    ~H"""
    <.synergy_section_card title="Recent Threat Detections">
      <%= if @security_summary.recent_critical_findings == [] do %>
        <div class="py-10 text-center text-xs text-(--muted) font-normal">
          No critical or high severity findings recorded recently.
        </div>
      <% else %>
        <div class="divide-y divide-(--border)">
          <div
            :for={f <- @security_summary.recent_critical_findings}
            class="py-3 first:pt-0 last:pb-0"
          >
            <div class="flex items-start justify-between gap-2 mb-1">
              <.synergy_badge tone={if(f.severity == "critical", do: :danger, else: :warning)}>
                {f.severity}
              </.synergy_badge>
              <span class="text-xs text-(--muted) font-mono truncate">{f.target}</span>
            </div>
            <h4 class="text-xs font-medium text-(--text-strong) line-clamp-2">
              {f.title}
            </h4>
            <div class="mt-1 flex items-center justify-between text-xs text-(--muted)">
              <.link
                navigate={
                  if f.domain_id,
                    do: ~p"/domains/#{f.domain_id}/security",
                    else: ~p"/ownership/projects/#{f.project_id}?tab=repositories"
                }
                class="hover:underline font-mono text-(--muted)"
              >
                {f.domain_name}
              </.link>
              <span :if={f.inserted_at}>
                {Calendar.strftime(f.inserted_at, "%b %d, %H:%M")}
              </span>
            </div>
          </div>
        </div>
      <% end %>
    </.synergy_section_card>
    """
  end

  defp native_scanner_cta_card(assigns) do
    ~H"""
    <div class="border border-(--border) bg-(--surface-muted) p-6 rounded-lg">
      <div class="flex items-center gap-3 mb-3">
        <div class="p-2 bg-(--surface-muted) text-(--text-strong) rounded-sm">
          <.icon name="hero-bolt" class="w-4 h-4" />
        </div>
        <div>
          <h4 class="text-xs font-semibold text-(--text-strong)">
            On-Demand Native Scanner
          </h4>
          <p class="text-xs text-(--muted)">In-process BEAM lightweight audit</p>
        </div>
      </div>
      <p class="text-xs text-(--muted) font-normal mb-4">
        Runs 35+ targeted vulnerability probes, SSL/TLS 1.0 & 1.1 handshake tests, HTTP security headers analysis, and port checks without external dependencies.
      </p>
      <.link
        navigate={~p"/domains"}
        class="btn-line w-full !text-xs !py-2.5 inline-flex items-center justify-center gap-2"
      >
        Go to Domains for Bulk Scan <.icon name="hero-arrow-right" class="w-3.5 h-3.5" />
      </.link>
    </div>
    """
  end
end
