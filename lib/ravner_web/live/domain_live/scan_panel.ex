defmodule RavnerWeb.DomainLive.ScanPanel do
  @moduledoc """
  LiveComponent for domain scan controls: Discovery scans, Accessibility WCAG scans,
  Lighthouse performance audits, and automation scheduling settings.
  """
  use RavnerWeb, :live_component

  alias Ravner.Domains.Domain
  alias RavnerWeb.DomainLive.ScanCoordinator
  import RavnerWeb.DomainLive.ScanSchedule
  import RavnerWeb.DomainLive.ScanQualityPanels

  @impl true
  def mount(socket) do
    {:ok, socket}
  end

  @impl true
  def update(assigns, socket) do
    scannable? = Domain.scannable?(assigns.domain)

    socket =
      socket
      |> assign(assigns)
      |> assign(:scannable?, scannable?)

    {:ok, socket}
  end

  @impl true
  def handle_event("scan_all", _params, socket) do
    ScanCoordinator.handle_scan_all(socket)
  end

  @impl true
  def handle_event("scan_deep_tech", _params, socket) do
    ScanCoordinator.handle_scan_deep_tech(socket)
  end

  @impl true
  def handle_event("scan_dnsx", _params, socket) do
    ScanCoordinator.handle_scan_dnsx(socket)
  end

  @impl true
  def handle_event("scan_httpx", _params, socket) do
    ScanCoordinator.handle_scan_httpx(socket)
  end

  @impl true
  def handle_event("scan_rdap", _params, socket) do
    ScanCoordinator.handle_scan_rdap(socket)
  end

  @impl true
  def handle_event("scan_subdomains", _params, socket) do
    ScanCoordinator.handle_scan_subdomains(socket)
  end

  @impl true
  def handle_event("scan_a11y", _params, socket) do
    ScanCoordinator.handle_scan_a11y(socket)
  end

  @impl true
  def handle_event("scan_lighthouse", _params, socket) do
    ScanCoordinator.handle_scan_lighthouse(socket)
  end

  @impl true
  def handle_event("update_scheduling", params, socket) do
    ScanCoordinator.handle_update_scheduling(socket, params, fn s ->
      # Notify parent to reload domain
      send(
        self(),
        {:domain_updated, Ravner.Domains.get_domain_with_preloads!(s.assigns.domain.id)}
      )

      s
    end)
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(
        assigns,
        :scan_disabled?,
        assigns.scanning || !is_nil(assigns.running_security_scan) || !assigns.can_scan? ||
          !assigns.scannable?
      )

    ~H"""
    <div id="scan-panel-component" class="space-y-6">
      <%!-- Discovery --%>
      <RavnerWeb.DS.card id="discovery-scan-panel">
        <div class="flex items-center justify-between gap-3">
          <RavnerWeb.DS.panel_title>Discovery</RavnerWeb.DS.panel_title>
          <RavnerWeb.DS.tag
            :if={!@scannable?}
            title={"Scanning is disabled for #{@domain.lifecycle_state} domains"}
          >
            {@domain.lifecycle_state |> Atom.to_string() |> String.replace("_", " ")}
          </RavnerWeb.DS.tag>
        </div>

        <div class="mt-5 space-y-5">
          <div class="space-y-2">
            <RavnerWeb.DS.button
              variant={:primary}
              class="w-full justify-center"
              phx-click="scan_all"
              phx-target={@myself}
              disabled={@scan_disabled?}
              title={scan_disabled_title(@can_scan?, @scannable?, @domain.lifecycle_state)}
            >
              <%= if @scanning && @active_scan_kind == :all do %>
                Scanning…
              <% else %>
                <.icon name="hero-bolt" class="size-3.5" /> Run all scans
              <% end %>
            </RavnerWeb.DS.button>

            <RavnerWeb.DS.button
              :if={@domain.technical_status != :redirect}
              id="scan-deep-tech"
              class="w-full justify-center"
              phx-click="scan_deep_tech"
              phx-target={@myself}
              disabled={@scan_disabled?}
              title={scan_disabled_title(@can_scan?, @scannable?, @domain.lifecycle_state)}
            >
              <%= if @scanning && @active_scan_kind == :deep_tech do %>
                Scanning…
              <% else %>
                <.icon name="hero-magnifying-glass" class="size-3.5" /> Scan tech stack
              <% end %>
            </RavnerWeb.DS.button>

            <p :if={@domain.technical_status == :redirect} class="text-xs text-(--muted)">
              Deep scans unavailable. This domain redirects externally.
            </p>
          </div>

          <div class="space-y-2 border-t border-(--border) pt-4">
            <p class="eyebrow">Individual probes</p>
            <RavnerWeb.DS.button
              :for={
                {event, kind, icon, label, meta} <- [
                  {"scan_dnsx", :dnsx, "hero-server", "DNS records", "dnsx"},
                  {"scan_httpx", :httpx, "hero-globe-alt", "HTTP / TLS probe", "httpx"},
                  {"scan_rdap", :rdap, "hero-identification", "RDAP / WHOIS", "whois"},
                  {"scan_subdomains", :subdomains, "hero-rectangle-stack", "Subdomains", "crt.sh"}
                ]
              }
              variant={:secondary}
              class="w-full justify-between"
              phx-click={event}
              phx-target={@myself}
              disabled={@scan_disabled?}
              title={scan_disabled_title(@can_scan?, @scannable?, @domain.lifecycle_state)}
            >
              <span class="flex items-center gap-2">
                <.icon name={icon} class="size-3.5 text-(--muted)" /> {label}
              </span>
              <%= if @scanning && @active_scan_kind == kind do %>
                <span class="size-3 animate-spin rounded-full border border-current border-t-transparent">
                </span>
              <% else %>
                <span class="font-mono text-xs text-(--muted)">{meta}</span>
              <% end %>
            </RavnerWeb.DS.button>
          </div>
        </div>
      </RavnerWeb.DS.card>

      {render_slot(@inner_block)}

      <.scan_quality_panels
        domain={@domain}
        a11y_scannable?={@a11y_scannable?}
        scanning={@scanning}
        a11y_running?={@a11y_running?}
        can_scan?={@can_scan?}
        a11y_scan={@a11y_scan}
        lighthouse_scan={@lighthouse_scan}
        lighthouse_running?={@lighthouse_running?}
        myself={@myself}
      />

      <.scan_schedule
        domain={@domain}
        can_manage?={@can_manage?}
        myself={@myself}
      />
    </div>
    """
  end

  defp scan_disabled_title(false, _scannable?, _state),
    do: "Insufficient permissions to scan this domain"

  defp scan_disabled_title(true, false, state) do
    label = state |> Atom.to_string() |> String.replace("_", " ")
    "Scanning is disabled for #{label} domains"
  end

  defp scan_disabled_title(true, true, _state), do: nil
end
