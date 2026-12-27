defmodule RavnerWeb.DomainLive.SecurityPostureComponent do
  @moduledoc """
  LiveComponent encapsulating the Security Posture view and manual triggers.
  """
  use RavnerWeb, :live_component

  alias Ravner.Domains.Domain
  alias Ravner.SecurityScans
  alias RavnerWeb.Components.DomainModals

  @impl true
  def mount(socket) do
    {:ok, assign(socket, :show_findings_modal, false)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="security-posture-component">
      <.forgotten_alias :if={alias_only?(@domain)} findings={@card_findings} />
      <%= if Domain.hide_scoring?(@domain) do %>
        <RavnerWeb.DS.card class="p-6">
          <RavnerWeb.DS.panel_title>Security posture</RavnerWeb.DS.panel_title>
          <RavnerWeb.DS.empty_block class="mt-4">
            <p class="text-sm text-(--muted)">
              <%= case @domain.lifecycle_state do %>
                <% :placeholder -> %>
                  Security scanning does not apply to placeholder domains.
                <% :redirect_internal -> %>
                  Security is inherited from the redirect target.
                <% :redirect_external -> %>
                  Security scanning does not apply. The domain redirects to an external site.
                <% _ -> %>
                  Security scanning is not available.
              <% end %>
            </p>
            <p :if={@domain.redirect_target_url} class="mt-2 break-all text-xs text-(--muted)">
              →
              <%= if @domain.lifecycle_state == :redirect_internal && @domain.redirect_target_domain_id do %>
                <RavnerWeb.DS.text_link navigate={~p"/domains/#{@domain.redirect_target_domain_id}"}>
                  {@domain.redirect_target_url}
                </RavnerWeb.DS.text_link>
              <% else %>
                {@domain.redirect_target_url}
              <% end %>
            </p>
          </RavnerWeb.DS.empty_block>
        </RavnerWeb.DS.card>
      <% else %>
        <RavnerWeb.DS.card class="p-6">
          <div class="flex flex-wrap items-start justify-between gap-3">
            <RavnerWeb.DS.panel_title>Security posture</RavnerWeb.DS.panel_title>
            <RavnerWeb.DS.button
              :if={@running_security_scan && @current_scope && @current_scope.admin?}
              size={:xs}
              phx-click="clear_scans"
              phx-target={@myself}
              data-confirm="Force clear the running security scan for this domain?"
              title="Clear scan"
              aria-label="Clear scan"
            >
              <.icon name="hero-x-circle" class="size-3.5" /> Clear
            </RavnerWeb.DS.button>
          </div>

          <div class="mt-5 flex flex-col gap-3">
            <%= cond do %>
              <% @domain.technical_status == :redirect -> %>
                <p class="text-sm text-(--muted)">
                  Security scan unavailable. The domain redirects externally.
                </p>
              <% not Ravner.Domains.Domain.scannable?(@domain) -> %>
                <p class="text-sm text-(--muted)">
                  Security scan unavailable. Domain is {@domain.lifecycle_state
                  |> Atom.to_string()
                  |> String.replace("_", " ")}.
                </p>
              <% true -> %>
                <%= if Ravner.Accounts.ScopeResolver.can_scan_domain?(@current_scope, @domain) do %>
                  <div class="flex flex-col gap-2">
                    <RavnerWeb.DS.button
                      id="run-security-scan"
                      variant={:primary}
                      phx-click="run_security_scan"
                      phx-target={@myself}
                      disabled={!is_nil(@running_security_scan) || @scanning}
                    >
                      <.icon name="hero-bolt" class="size-3.5" /> Run security scan
                    </RavnerWeb.DS.button>
                    <RavnerWeb.DS.button
                      id="run-breach-scan"
                      title="Check dark web infostealer logs and compromised credentials via Hudson Rock OSINT"
                      phx-click="run_breach_scan"
                      phx-target={@myself}
                      disabled={!is_nil(@running_security_scan) || @scanning}
                    >
                      <.icon name="hero-finger-print" class="size-3.5" /> Check dark web leaks
                    </RavnerWeb.DS.button>
                  </div>
                <% end %>
            <% end %>
          </div>

          <div id="security-scan-card" class="mt-6 flex flex-col gap-4">
            <RavnerWeb.DS.card :if={@running_security_scan} class="p-4">
              <div class="flex items-center justify-between gap-3">
                <span class="text-sm font-semibold text-(--text-strong)">
                  {scan_title(@running_security_scan)}
                </span>
                <RavnerWeb.DS.status_badge tone={:info}>Running</RavnerWeb.DS.status_badge>
              </div>
              <div class="mt-3 flex justify-between text-xs text-(--muted)">
                <span>
                  Phase: {scan_phase_label(
                    @running_security_scan.progress,
                    @running_security_scan.tool
                  )}
                </span>
                <span>{@running_security_scan.progress}%</span>
              </div>
              <RavnerWeb.DS.meter value={@running_security_scan.progress} class="mt-2" />
            </RavnerWeb.DS.card>

            <%= if @latest_security_scan do %>
              <%!-- Chips use the same counts as the header badges (all active sources, including
                   breach), so the card never says "clean" while a badge shows findings. --%>
              <% active_total = Enum.sum(Map.values(@severity_counts)) %>
              <RavnerWeb.DS.card class="p-4">
                <p id="combined-findings-note" class="mb-3 text-xs text-(--muted)">
                  Combined from recent scans and linked repositories. Each check uses its newest
                  measured result, so a later partial scan does not remove earlier results.
                </p>
                <p
                  :if={@check_sources != []}
                  id="check-sources"
                  class="mb-3 flex flex-wrap gap-x-3 gap-y-1 text-xs text-(--muted)"
                >
                  <span :for={{phase, at, mode} <- @check_sources} class="whitespace-nowrap">
                    {check_label(phase)}
                    <span class="tabular-nums opacity-75">
                      {Calendar.strftime(at, "%d %b %H:%M")}
                    </span>
                    <abbr
                      :if={mode}
                      title={"#{String.capitalize(mode)} scan"}
                      class="ml-0.5 rounded bg-(--surface-muted) px-1 text-[10px] uppercase no-underline opacity-80"
                    >
                      {String.slice(mode, 0, 1)}
                    </abbr>
                  </span>
                </p>
                <p
                  :if={newer_failed_scan?(assigns)}
                  id="newer-scan-failed"
                  class="mb-3 rounded-md bg-(--surface-muted) px-3 py-2 text-sm text-(--warning)"
                >
                  A newer scan failed on {Calendar.strftime(
                    @latest_failed_security_scan.inserted_at,
                    "%Y-%m-%d %H:%M"
                  )}. The results below are from {Calendar.strftime(
                    @latest_security_scan.inserted_at,
                    "%Y-%m-%d %H:%M"
                  )}.
                </p>
                <div class="flex flex-wrap items-center justify-between gap-3">
                  <div class="flex items-center gap-2">
                    <span class="text-sm font-semibold text-(--text-strong)">
                      {scan_title(@latest_security_scan)}
                    </span>
                    <% {badge_tone, badge_label} =
                      reliability_badge(@latest_security_scan.reliability) %>
                    <RavnerWeb.DS.status_badge tone={badge_tone}>
                      {badge_label}
                    </RavnerWeb.DS.status_badge>
                  </div>
                  <div class="flex items-center gap-3">
                    <span class="text-xs text-(--muted)">
                      {Calendar.strftime(
                        @latest_security_scan.completed_at || @latest_security_scan.inserted_at,
                        "%Y-%m-%d %H:%M"
                      )}
                    </span>
                    <RavnerWeb.DS.button
                      :if={@current_scope && @current_scope.admin?}
                      size={:xs}
                      aria-label="Delete scan"
                      title="Delete scan"
                      phx-click="delete_scan"
                      phx-value-id={@latest_security_scan.id}
                      phx-target={@myself}
                      data-confirm="Delete this scan and its findings?"
                    >
                      <.icon name="hero-trash" class="size-3.5" />
                    </RavnerWeb.DS.button>
                  </div>
                </div>

                <p :if={@latest_security_scan.summary} class="mt-3 truncate text-sm text-(--muted)">
                  {@latest_security_scan.summary}
                </p>

                <%= if active_total > 0 do %>
                  <div id="severity-chips" class="mt-4 flex flex-wrap gap-2">
                    <.severity_chip
                      label="Critical"
                      value={@severity_counts.critical}
                      dot="bg-(--danger)"
                    />
                    <.severity_chip
                      label="High"
                      value={@severity_counts.high}
                      dot="bg-(--warning)"
                    />
                    <.severity_chip
                      label="Medium"
                      value={@severity_counts.medium}
                      dot="bg-(--accent)"
                    />
                    <.severity_chip
                      label="Low"
                      value={@severity_counts.low}
                      dot="bg-(--muted)"
                    />
                    <.severity_chip
                      :if={@severity_counts.info > 0}
                      label="Info"
                      value={@severity_counts.info}
                      dot="bg-(--surface-muted)"
                    />
                  </div>
                <% else %>
                  <div class="mt-3">
                    <%= if @latest_security_scan.reliability == "complete" and not RavnerWeb.UnassignedRepos.findings?(@unassigned_repos) do %>
                      <RavnerWeb.DS.status_badge tone={:success}>
                        No vulnerabilities or exposures detected
                      </RavnerWeb.DS.status_badge>
                    <% else %>
                      <RavnerWeb.DS.status_badge tone={:warning}>
                        No findings in the checks that ran. Not verified clean: coverage is incomplete
                        or the project has unassigned repositories with findings.
                      </RavnerWeb.DS.status_badge>
                    <% end %>
                  </div>
                <% end %>
              </RavnerWeb.DS.card>
            <% else %>
              <%!-- No surface scan yet, but repository or breach findings may still be active. --%>
              <RavnerWeb.DS.card
                :if={Enum.sum(Map.values(@severity_counts)) > 0}
                class="p-4"
                id="security-findings-without-scan"
              >
                <span class="text-sm font-semibold text-(--text-strong)">
                  Findings from repositories, breach intelligence and DNS
                </span>
                <div id="severity-chips" class="mt-4 flex flex-wrap gap-2">
                  <.severity_chip
                    label="Critical"
                    value={@severity_counts.critical}
                    dot="bg-(--danger)"
                  />
                  <.severity_chip label="High" value={@severity_counts.high} dot="bg-(--warning)" />
                  <.severity_chip label="Medium" value={@severity_counts.medium} dot="bg-(--accent)" />
                  <.severity_chip label="Low" value={@severity_counts.low} dot="bg-(--muted)" />
                  <.severity_chip
                    :if={@severity_counts.info > 0}
                    label="Info"
                    value={@severity_counts.info}
                    dot="bg-(--surface-muted)"
                  />
                </div>
              </RavnerWeb.DS.card>
              <RavnerWeb.DS.empty_block
                :if={is_nil(@running_security_scan) and Enum.sum(Map.values(@severity_counts)) == 0}
                title="No vulnerability scan yet"
              >
                Run a security scan to check dependencies and exposures.
              </RavnerWeb.DS.empty_block>
            <% end %>

            <RavnerWeb.DS.card :if={assigns[:latest_breach_scan] && @latest_breach_scan} class="p-4">
              <div class="flex flex-wrap items-center justify-between gap-3">
                <div class="flex items-center gap-2">
                  <span class="text-sm font-semibold text-(--text-strong)">
                    Dark web intelligence
                  </span>
                  <RavnerWeb.DS.status_badge tone={:success}>Completed</RavnerWeb.DS.status_badge>
                </div>
                <div class="flex items-center gap-3">
                  <span class="text-xs text-(--muted)">
                    {Calendar.strftime(
                      @latest_breach_scan.completed_at || @latest_breach_scan.inserted_at,
                      "%Y-%m-%d %H:%M"
                    )}
                  </span>
                  <RavnerWeb.DS.button
                    :if={@current_scope && @current_scope.admin?}
                    size={:xs}
                    aria-label="Delete scan"
                    title="Delete scan"
                    phx-click="delete_scan"
                    phx-value-id={@latest_breach_scan.id}
                    phx-target={@myself}
                    data-confirm="Delete this dark web breach scan?"
                  >
                    <.icon name="hero-trash" class="size-3.5" />
                  </RavnerWeb.DS.button>
                </div>
              </div>
              <p
                :if={@latest_breach_scan.summary}
                class="mt-3 flex items-center gap-2 text-sm text-(--muted)"
              >
                <.icon
                  :if={
                    String.contains?(@latest_breach_scan.summary, "Hot") or
                      String.contains?(@latest_breach_scan.summary, "🔥")
                  }
                  name="hero-fire"
                  class="size-3.5 shrink-0 text-(--danger)"
                />
                <span class="truncate">{@latest_breach_scan.summary}</span>
              </p>
            </RavnerWeb.DS.card>

            <RavnerWeb.DS.card
              :if={
                @latest_failed_security_scan && is_nil(@latest_security_scan) &&
                  is_nil(assigns[:latest_breach_scan])
              }
              class="p-4"
            >
              <div class="flex items-start justify-between gap-3">
                <div class="min-w-0">
                  <RavnerWeb.DS.status_badge tone={:danger}>
                    Last scan failed
                  </RavnerWeb.DS.status_badge>
                  <p class="mt-2 text-sm text-(--muted)">
                    {@latest_failed_security_scan.error_message}
                  </p>
                </div>
                <RavnerWeb.DS.button
                  :if={@current_scope && @current_scope.admin?}
                  size={:xs}
                  aria-label="Delete failed scan"
                  phx-click="delete_scan"
                  phx-value-id={@latest_failed_security_scan.id}
                  phx-target={@myself}
                  data-confirm="Delete this failed scan?"
                >
                  <.icon name="hero-trash" class="size-3" /> Delete
                </RavnerWeb.DS.button>
              </div>
            </RavnerWeb.DS.card>

            <RavnerWeb.UnassignedRepos.notice
              project_id={@domain.project_id}
              repos={@unassigned_repos}
            />

            <div class="pt-1">
              <RavnerWeb.DS.link_button
                id="view-full-security-report-btn"
                navigate={~p"/domains/#{@domain.id}/security"}
                class="w-full justify-center"
              >
                <.icon name="hero-shield-check" class="size-4" /> View security report
              </RavnerWeb.DS.link_button>
            </div>
          </div>
        </RavnerWeb.DS.card>

        <DomainModals.security_findings_modal
          :if={@show_findings_modal && @latest_security_scan}
          findings={@card_findings}
          target={@myself}
        />
      <% end %>
    </div>
    """
  end

  defp notify_flash(socket, kind, msg) do
    send(self(), {:put_flash, kind, msg})
    put_flash(socket, kind, msg)
  end

  @impl true
  def handle_event("toggle_findings_modal", _, socket) do
    {:noreply, assign(socket, :show_findings_modal, !socket.assigns.show_findings_modal)}
  end

  @impl true
  def handle_event("run_security_scan", params, socket) do
    domain = socket.assigns.domain

    cond do
      not Ravner.Accounts.ScopeResolver.can_scan_domain?(
        socket.assigns[:current_scope],
        domain
      ) ->
        {:noreply,
         notify_flash(socket, :error, "You don't have permission to perform this action.")}

      not Ravner.Domains.Domain.scannable?(domain) ->
        {:noreply,
         notify_flash(
           socket,
           :error,
           "Security scanning is disabled for #{domain.lifecycle_state} domains."
         )}

      socket.assigns.running_security_scan ->
        {:noreply, notify_flash(socket, :error, "A security scan is already in progress.")}

      true ->
        liveview_pid = self()
        user_id = socket.assigns.current_scope.user.id

        mode =
          case params["mode"] do
            "heavy" -> :heavy
            "light" -> :light
            _ -> nil
          end

        case SecurityScans.run_security_scan(domain.id, liveview_pid, user_id, mode) do
          {:ok, _scan} ->
            send(liveview_pid, :refresh_security_scans)
            {:noreply, socket}

          {:error, reason} ->
            {:noreply, notify_flash(socket, :error, reason)}
        end
    end
  end

  @impl true
  def handle_event("run_breach_scan", _params, socket) do
    domain = socket.assigns.domain

    cond do
      not Ravner.Accounts.ScopeResolver.can_scan_domain?(
        socket.assigns[:current_scope],
        domain
      ) ->
        {:noreply,
         notify_flash(socket, :error, "You don't have permission to perform this action.")}

      not Ravner.Domains.Domain.scannable?(domain) ->
        {:noreply,
         notify_flash(
           socket,
           :error,
           "Security scanning is disabled for #{domain.lifecycle_state} domains."
         )}

      socket.assigns.running_security_scan ->
        {:noreply, notify_flash(socket, :error, "A security scan is already in progress.")}

      true ->
        liveview_pid = self()
        user_id = socket.assigns.current_scope.user.id

        case SecurityScans.run_breach_scan(domain.id, liveview_pid, user_id) do
          {:ok, _scan} ->
            send(liveview_pid, :refresh_security_scans)
            {:noreply, socket}

          {:error, reason} ->
            {:noreply, notify_flash(socket, :error, reason)}
        end
    end
  end

  @impl true
  def handle_event("clear_scans", _, %{assigns: %{current_scope: scope}} = socket)
      when is_nil(scope) or not scope.admin? do
    {:noreply, notify_flash(socket, :error, "Admin access required.")}
  end

  @impl true
  def handle_event("clear_scans", _, socket) do
    domain_id = socket.assigns.domain.id
    SecurityScans.clear_running_scans(domain_id)

    send(self(), :refresh_security_scans)

    {:noreply, notify_flash(socket, :info, "Running scans cleared.")}
  end

  @impl true
  def handle_event("delete_scan", _, %{assigns: %{current_scope: scope}} = socket)
      when is_nil(scope) or not scope.admin? do
    {:noreply, notify_flash(socket, :error, "Admin access required.")}
  end

  @impl true
  def handle_event("delete_scan", %{"id" => scan_id}, socket) do
    scan_id = String.to_integer(scan_id)

    case SecurityScans.get_scan(scan_id) do
      nil ->
        {:noreply, notify_flash(socket, :error, "Scan not found.")}

      scan ->
        SecurityScans.delete_scan(scan)
        send(self(), :refresh_security_scans)
        {:noreply, socket}
    end
  end

  # Badge for the latest completed scan: green only when every measured phase completed.
  defp reliability_badge("complete"), do: {:success, "Completed"}
  defp reliability_badge("partial"), do: {:warning, "Partial coverage"}
  defp reliability_badge("unverified"), do: {:danger, "Unverified"}
  defp reliability_badge(_), do: {:neutral, "Coverage unknown"}

  defp newer_failed_scan?(%{
         latest_failed_security_scan: %{inserted_at: failed_at},
         latest_security_scan: %{inserted_at: done_at}
       })
       when not is_nil(failed_at) and not is_nil(done_at),
       do: NaiveDateTime.compare(failed_at, done_at) == :gt

  defp newer_failed_scan?(_), do: false

  defp scan_title(%{tool: "breach_lookup"}), do: "Dark Web & Stealer Intelligence"
  defp scan_title(%{tool: "light_scan"}), do: "Security Scan (Light)"
  defp scan_title(%{tool: "security_scan"}), do: "Security Scan (Deep)"
  defp scan_title(_), do: "Security Scan"

  defp scan_phase_label(progress, "breach_lookup") when is_integer(progress) do
    cond do
      progress < 40 -> "Contacting intelligence feed"
      progress < 75 -> "Analyzing stealer logs & recency"
      true -> "Finalizing"
    end
  end

  defp scan_phase_label(progress, _) when is_integer(progress) do
    cond do
      progress < 30 -> "HTTP probe"
      progress < 55 -> "Tech fingerprinting"
      progress < 85 -> "Vulnerability & CVE scan"
      true -> "Finalizing"
    end
  end

  defp scan_phase_label(_, _), do: "Starting"

  defp check_label("cve"), do: "CVE"
  defp check_label("tls_headers"), do: "TLS and headers"
  defp check_label("port_probe"), do: "Ports"
  defp check_label("naabu"), do: "Port scan"
  defp check_label("http_probe"), do: "HTTP"
  defp check_label("curated_probes"), do: "Probes"
  defp check_label("mail"), do: "Mail records"
  defp check_label("dns_alias"), do: "DNS alias"
  defp check_label("security_txt"), do: "security.txt"
  defp check_label("scanner"), do: "Scanner"
  defp check_label(other), do: other

  # The security report is closed for these domains, so the finding is shown in full here.
  defp alias_only?(domain),
    do: Domain.hide_scoring?(domain) or not Domain.scannable?(domain)

  attr :findings, :list, required: true

  defp forgotten_alias(assigns) do
    assigns = assign(assigns, :found, Enum.filter(assigns.findings, &alias_finding?/1))

    ~H"""
    <RavnerWeb.DS.card :if={@found != []} id="forgotten-alias" class="mb-6 p-6">
      <div :for={finding <- @found}>
        <div class="flex flex-wrap items-center gap-2">
          <RavnerWeb.DS.status_badge tone={if finding.severity == "low", do: :neutral, else: :danger}>
            {finding.severity}
          </RavnerWeb.DS.status_badge>
          <RavnerWeb.DS.panel_title>{finding.title}</RavnerWeb.DS.panel_title>
        </div>
        <p class="mt-3 text-sm text-(--text)">{finding.detail["description"]}</p>
        <p class="mt-3 break-all font-mono text-xs text-(--muted)">
          <span class="whitespace-pre-line">{finding.detail["evidence"]}</span>
        </p>
      </div>
    </RavnerWeb.DS.card>
    """
  end

  defp alias_finding?(finding), do: (finding.detail || %{})["source"] == "alias_audit"

  defp severity_chip(assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1.5 rounded-md border border-(--border) px-2 py-1 text-xs text-(--muted)">
      <span class={["size-2 rounded-full", @dot]} />
      <span class="font-semibold tabular-nums text-(--text-strong)">{@value}</span>
      {@label}
    </span>
    """
  end
end
