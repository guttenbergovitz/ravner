defmodule RavnerWeb.DomainLive.SecurityReport do
  @moduledoc """
  Comprehensive security findings and threat posture report for a domain.

  Aggregates and categorizes findings from:
  - Curated high-impact exposure probes (.env, .git, debug panels)
  - Zero-lag OSV.dev CVE vulnerability intelligence
  - In-process TLS protocol and HTTP security headers audit
  - Sensitive TCP ports and exposed database services
  - Hudson Rock dark web infostealer & credential intelligence
  """
  use RavnerWeb, :live_view

  alias Ravner.Domains
  alias Ravner.Domains.Domain
  alias Ravner.Inventory
  alias Ravner.Scans.RepoScanner
  alias Ravner.SecurityScans
  alias RavnerWeb.Components.DomainModals
  alias RavnerWeb.DomainLive.RepoScanMessage

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    domain = Domains.get_domain_with_preloads!(id)

    if Ravner.Accounts.ScopeResolver.can_view_domain?(socket.assigns[:current_scope], domain) do
      if Domain.scannable?(domain) do
        socket =
          socket
          |> assign(:domain, domain)
          |> assign(:page_title, "Security Report — #{domain.name}")
          |> assign(:active_tab, :all)
          |> assign(:selected_severity, nil)
          |> assign(:search_query, "")
          |> assign(:selected_finding, nil)
          |> assign(:repo_scan_running, false)
          |> load_report_data(domain.id)

        if connected?(socket) do
          Phoenix.PubSub.subscribe(Ravner.PubSub, "security_scan:domain:#{domain.id}")
        end

        {:ok, socket}
      else
        # Non-scannable domains (redirects, placeholders, archived) → redirect to domain show
        {:ok,
         socket
         |> put_flash(
           :info,
           "Security scanning not applicable for #{domain.lifecycle_state} domains."
         )
         |> push_navigate(to: ~p"/domains/#{domain.id}")}
      end
    else
      {:ok,
       socket
       |> put_flash(:error, "You do not have permission to view this domain.")
       |> push_navigate(to: ~p"/domains")}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab =
      case params["tab"] do
        "cves" -> :cves
        "exposures" -> :exposures
        "tls_headers" -> :tls_headers
        "ports" -> :ports
        "breach" -> :breach
        "history" -> :history
        _ -> :all
      end

    severity =
      case params["severity"] do
        s when s in ["critical", "high", "medium", "low", "info"] -> s
        _ -> nil
      end

    {:noreply,
     socket
     |> assign(:active_tab, tab)
     |> assign(:selected_severity, severity)}
  end

  # ─── Event Handlers ────────────────────────────────────────────────────────

  @tab_map %{
    "all" => :all,
    "cves" => :cves,
    "exposures" => :exposures,
    "tls_headers" => :tls_headers,
    "ports" => :ports,
    "breach" => :breach,
    "history" => :history
  }

  @impl true
  def handle_event("set_tab", %{"tab" => tab_str}, socket) do
    tab = Map.get(@tab_map, tab_str, :all)
    {:noreply, assign(socket, :active_tab, tab)}
  end

  @impl true
  def handle_event("filter_severity", %{"severity" => severity}, socket) do
    new_severity = if severity == "all" or severity == "", do: nil, else: severity
    {:noreply, assign(socket, :selected_severity, new_severity)}
  end

  @impl true
  def handle_event("search", %{"q" => query}, socket) do
    {:noreply, assign(socket, :search_query, query)}
  end

  @impl true
  def handle_event("select_finding", %{"id" => id_str}, socket) do
    finding = Enum.find(socket.assigns.all_findings, &(to_string(&1.id) == id_str))
    {:noreply, assign(socket, :selected_finding, finding)}
  end

  @impl true
  def handle_event("close_finding_detail", _params, socket) do
    {:noreply, assign(socket, :selected_finding, nil)}
  end

  @impl true
  def handle_event("run_security_scan", _params, socket) do
    if Ravner.Accounts.ScopeResolver.can_scan_domain?(
         socket.assigns.current_scope,
         socket.assigns.domain
       ) do
      domain = socket.assigns.domain
      liveview_pid = self()
      user_id = socket.assigns.current_scope.user.id

      if socket.assigns.running_scan do
        {:noreply, put_flash(socket, :error, "A scan is already in progress.")}
      else
        case SecurityScans.run_security_scan(domain.id, liveview_pid, user_id, :light) do
          {:ok, scan} ->
            {:noreply,
             socket
             |> assign(:running_scan, scan)
             |> put_flash(:info, "Lightweight security scan initiated.")}

          {:error, reason} ->
            {:noreply, put_flash(socket, :error, reason)}
        end
      end
    else
      {:noreply, put_flash(socket, :error, "You don't have permission to perform this action.")}
    end
  end

  @impl true
  def handle_event("run_breach_scan", _params, socket) do
    if Ravner.Accounts.ScopeResolver.can_scan_domain?(
         socket.assigns.current_scope,
         socket.assigns.domain
       ) do
      domain = socket.assigns.domain
      liveview_pid = self()
      user_id = socket.assigns.current_scope.user.id

      if socket.assigns.running_scan do
        {:noreply, put_flash(socket, :error, "A scan is already in progress.")}
      else
        case SecurityScans.run_breach_scan(domain.id, liveview_pid, user_id) do
          {:ok, scan} ->
            {:noreply,
             socket
             |> assign(:running_scan, scan)
             |> put_flash(:info, "Dark web breach scan initiated.")}

          {:error, reason} ->
            {:noreply, put_flash(socket, :error, reason)}
        end
      end
    else
      {:noreply, put_flash(socket, :error, "You don't have permission to perform this action.")}
    end
  end

  @impl true
  def handle_event("run_repo_scan", _params, socket) do
    cond do
      socket.assigns.repo_scan_running ->
        {:noreply, socket}

      not Ravner.Accounts.ScopeResolver.can_scan_domain?(
        socket.assigns.current_scope,
        socket.assigns.domain
      ) ->
        {:noreply, put_flash(socket, :error, "You don't have permission to perform this action.")}

      true ->
        domain_id = socket.assigns.domain.id

        scan_fun =
          Application.get_env(
            :ravner,
            :domain_repo_scan_fun,
            &RepoScanner.scan_domain_repositories/1
          )

        {:noreply,
         socket
         |> assign(:repo_scan_running, true)
         |> start_async(:repo_scan, fn -> scan_fun.(domain_id) end)}
    end
  end

  # The repository scan runs off the LiveView process. The button stays disabled until it ends,
  # so a second click cannot start a second scan.
  @impl true
  def handle_async(:repo_scan, result, socket) do
    socket = assign(socket, :repo_scan_running, false)

    case result do
      {:ok, {:ok, results}} ->
        {level, msg} = RepoScanMessage.for_results(results)

        {:noreply,
         socket
         |> load_report_data(socket.assigns.domain.id)
         |> put_flash(level, msg)}

      {:ok, {:error, reason}} ->
        {:noreply, put_flash(socket, :error, "Repository scan failed: #{inspect(reason)}")}

      {:exit, reason} ->
        {:noreply, put_flash(socket, :error, "Repository scan failed: #{inspect(reason)}")}
    end
  end

  # Scans from other places (repo scan from admin or VCS panel, cron, another session).
  @impl true
  def handle_info({:security_scan_changed, _domain_id}, socket) do
    {:noreply, load_report_data(socket, socket.assigns.domain.id)}
  end

  # ─── LiveView Background Progress ──────────────────────────────────────────

  @impl true
  def handle_info({:scan_progress, scan_id, progress}, socket) do
    running =
      if socket.assigns.running_scan && socket.assigns.running_scan.id == scan_id do
        %{socket.assigns.running_scan | progress: progress}
      else
        SecurityScans.running_scan(socket.assigns.domain.id)
      end

    {:noreply, assign(socket, :running_scan, running)}
  end

  @impl true
  def handle_info({:scan_done, :security_scan, {:ok, scan}}, socket) do
    {:noreply,
     socket
     |> load_report_data(socket.assigns.domain.id)
     |> assign(:running_scan, nil)
     |> put_flash(:info, "Scan completed — #{scan.summary}")}
  end

  @impl true
  def handle_info({:scan_done, :security_scan, {:error, reason}}, socket) do
    {:noreply,
     socket
     |> load_report_data(socket.assigns.domain.id)
     |> assign(:running_scan, nil)
     |> put_flash(:error, "Scan failed: #{reason}")}
  end

  @impl true
  def handle_info(:refresh_security_scans, socket) do
    {:noreply, load_report_data(socket, socket.assigns.domain.id)}
  end

  # ─── Template Rendering ────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.section_shell
      flash={@flash}
      current_scope={@current_scope}
      current_path={assigns[:current_path] || ""}
      label="Inventory sections"
    >
      <:sidebar>
        <Layouts.page_sidebar
          current_path={assigns[:current_path]}
          current_scope={assigns[:current_scope]}
        />
      </:sidebar>
      <div class="py-2">
        <%!-- Breadcrumb --%>
        <RavnerWeb.DS.breadcrumb
          items={[
            {"Domains", ~p"/domains"},
            {@domain.name, ~p"/domains/#{@domain.id}"},
            {"Security report", nil}
          ]}
          class="mb-4"
        />

        <%!-- Header --%>
        <div class="flex flex-col md:flex-row md:items-center justify-between gap-4 mb-8">
          <div>
            <div class="flex items-center gap-3">
              <h1 class="text-2xl font-normal tracking-tight">Security & Threat Report</h1>
              <span class="text-xs font-mono text-(--muted) bg-(--surface-muted) px-2 py-0.5 rounded">
                {@domain.name}
              </span>
            </div>
            <p class="text-xs font-normal text-(--muted) mt-1">
              Automated in-process audit: CVE vulnerabilities, sensitive file exposures, TLS & security headers, port exposure, and dark web infostealers.
            </p>
          </div>

          <div class="flex items-center gap-2 shrink-0">
            <%= if Ravner.Accounts.ScopeResolver.can_scan_domain?(@current_scope, @domain) do %>
              <RavnerWeb.DS.button
                size={:sm}
                id="run-repo-scan-btn"
                phx-click="run_repo_scan"
                disabled={!is_nil(@running_scan) or @repo_scan_running}
              >
                <.icon name="hero-code-bracket" class="size-3.5" /> Scan Repositories
              </RavnerWeb.DS.button>

              <RavnerWeb.DS.button
                variant={:primary}
                size={:sm}
                id="run-security-scan-btn"
                phx-click="run_security_scan"
                disabled={!is_nil(@running_scan)}
              >
                <.icon name="hero-bolt" class="size-3.5" /> Run Security Scan
              </RavnerWeb.DS.button>

              <RavnerWeb.DS.button
                size={:sm}
                id="run-breach-scan-btn"
                phx-click="run_breach_scan"
                disabled={!is_nil(@running_scan)}
              >
                <.icon name="hero-finger-print" class="size-3.5" /> Check Dark Web Leaks
              </RavnerWeb.DS.button>
            <% end %>
          </div>
        </div>

        <%!-- Active scan progress banner --%>
        <%= if @running_scan do %>
          <div class="mb-6 border border-(--warning) bg-(--warning-soft) rounded-lg p-4">
            <div class="flex items-center justify-between mb-2">
              <span class="text-xs font-medium text-(--warning) flex items-center gap-2">
                <.icon name="hero-arrow-path" class="w-4 h-4 animate-spin text-(--warning)" />
                Scan in Progress ({scan_tool_title(@running_scan.tool)})
              </span>
              <span class="text-xs font-mono font-medium text-(--warning)">
                {@running_scan.progress}%
              </span>
            </div>
            <RavnerWeb.DS.bar
              value={@running_scan.progress}
              tone={:warning}
              label="Scan progress"
              class="h-1.5"
            />
          </div>
        <% end %>

        <%!-- High-Level Posture Metrics Grid --%>
        <div class="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-5 gap-3 mb-8">
          <%!-- Total Findings --%>
          <div class="card-line p-4">
            <div class="text-xs text-(--muted) mb-1">
              Total Findings
            </div>
            <div class="font-display text-2xl text-(--text-strong)">
              {length(@all_findings)}
            </div>
            <div class="flex items-center gap-2 mt-2 text-2xs">
              <span class="text-(--danger) font-medium font-mono">
                {@severity_counts.critical} crit
              </span>
              <span class="text-(--muted)">·</span>
              <span class="text-(--warning) font-medium font-mono">{@severity_counts.high} high</span>
              <span class="text-(--muted)">·</span>
              <span class="text-(--warning) font-medium font-mono">
                {@severity_counts.medium} med
              </span>
              <span :if={@severity_counts.low > 0} class="text-(--muted) font-mono">
                {@severity_counts.low} low
              </span>
              <span :if={@severity_counts.info > 0} class="text-(--muted) font-mono">
                {@severity_counts.info} info
              </span>
            </div>
          </div>

          <%!-- CVE Vulnerabilities --%>
          <div class="card-line p-4">
            <div class="text-xs text-(--muted) mb-1">CVEs & Vulnerabilities</div>
            <div class="font-display text-2xl text-(--text-strong)">
              {length(@cve_findings)}
            </div>
            <div class="text-2xs text-(--muted) font-normal mt-2 truncate">
              Dependencies and scanner results
            </div>
          </div>

          <%!-- Exposures & Probes --%>
          <div class="card-line p-4">
            <div class="text-xs text-(--muted) mb-1">
              Exposed Files & Panels
            </div>
            <div class="font-display text-2xl text-(--text-strong)">
              {length(@exposure_findings)}
            </div>
            <div class="text-2xs text-(--muted) font-normal mt-2 truncate">
              .env, .git, actuators, debuggers
            </div>
          </div>

          <%!-- Open Ports --%>
          <div class="card-line p-4">
            <div class="text-xs text-(--muted) mb-1">
              Exposed Ports
            </div>
            <div class="font-display text-2xl text-(--text-strong)">
              {length(@port_findings)}
            </div>
            <div class="text-2xs text-(--muted) font-normal mt-2 truncate">
              Databases & admin services
            </div>
          </div>

          <%!-- Dark Web Leaks --%>
          <div class="card-line p-4">
            <div class="text-xs text-(--muted) mb-1">
              Dark Web Infostealers
            </div>
            <div class="flex items-center gap-2 mt-0.5">
              <%= if @latest_breach_scan do %>
                <% heat =
                  get_in(
                    (@latest_breach_scan.raw_output &&
                       Jason.decode(@latest_breach_scan.raw_output) |> elem(1)) || %{},
                    ["heat"]
                  ) || "clean" %>
                <span class={[
                  "inline-flex items-center gap-1 text-xs font-medium px-2 py-0.5 rounded border",
                  heat == "hot" && "bg-(--danger-soft) text-(--danger) border-(--danger)",
                  heat == "recent" && "bg-(--warning-soft) text-(--warning) border-(--warning)",
                  heat == "historical" && "bg-(--surface-muted) text-(--muted) border-(--border)",
                  heat == "clean" && "bg-(--success-soft) text-(--success) border-(--success)"
                ]}>
                  <%= if heat == "hot" do %>
                    <.icon name="hero-fire" class="w-3.5 h-3.5 text-(--danger)" />
                  <% end %>
                  {String.upcase(heat)}
                </span>
              <% else %>
                <span class="text-sm font-normal text-(--muted)">Not checked</span>
              <% end %>
            </div>
            <div class="text-2xs text-(--muted) font-normal mt-2 truncate">
              Hudson Rock OSINT
            </div>
          </div>
        </div>

        <RavnerWeb.UnassignedRepos.notice
          project_id={@domain.project_id}
          repos={@unassigned_repos}
        />

        <%!-- Tab Navigation --%>
        <div class="mb-6">
          <RavnerWeb.DS.tab_list label="Security findings" class="tab-list-scroll">
            <RavnerWeb.DS.tab
              active={@active_tab == :all}
              phx-click="set_tab"
              phx-value-tab="all"
            >
              All Findings
              <RavnerWeb.DS.tag>{length(@all_findings)}</RavnerWeb.DS.tag>
            </RavnerWeb.DS.tab>
            <RavnerWeb.DS.tab
              active={@active_tab == :cves}
              phx-click="set_tab"
              phx-value-tab="cves"
            >
              CVEs & Vulnerabilities
              <RavnerWeb.DS.tag>{length(@cve_findings)}</RavnerWeb.DS.tag>
            </RavnerWeb.DS.tab>
            <RavnerWeb.DS.tab
              active={@active_tab == :exposures}
              phx-click="set_tab"
              phx-value-tab="exposures"
            >
              Exposed Files & Panels
              <RavnerWeb.DS.tag>{length(@exposure_findings)}</RavnerWeb.DS.tag>
            </RavnerWeb.DS.tab>
            <RavnerWeb.DS.tab
              active={@active_tab == :tls_headers}
              phx-click="set_tab"
              phx-value-tab="tls_headers"
            >
              TLS, Headers & Mail
              <RavnerWeb.DS.tag>{length(@tls_header_findings)}</RavnerWeb.DS.tag>
            </RavnerWeb.DS.tab>
            <RavnerWeb.DS.tab
              active={@active_tab == :ports}
              phx-click="set_tab"
              phx-value-tab="ports"
            >
              Exposed Ports
              <RavnerWeb.DS.tag>{length(@port_findings)}</RavnerWeb.DS.tag>
            </RavnerWeb.DS.tab>
            <RavnerWeb.DS.tab
              active={@active_tab == :breach}
              phx-click="set_tab"
              phx-value-tab="breach"
            >
              Dark Web Intelligence
              <RavnerWeb.DS.tag>{length(@breach_findings)}</RavnerWeb.DS.tag>
            </RavnerWeb.DS.tab>
            <RavnerWeb.DS.tab
              active={@active_tab == :history}
              phx-click="set_tab"
              phx-value-tab="history"
            >
              Scan History
              <RavnerWeb.DS.tag>{length(@past_scans)}</RavnerWeb.DS.tag>
            </RavnerWeb.DS.tab>
          </RavnerWeb.DS.tab_list>
        </div>

        <%!-- Tab Content --%>
        <%= cond do %>
          <% @active_tab == :history -> %>
            <.scan_history_tab scans={@past_scans} />
          <% @active_tab == :breach -> %>
            <.breach_intelligence_tab
              latest_breach_scan={@latest_breach_scan}
              findings={@breach_findings}
              domain={@domain}
            />
          <% true -> %>
            <.scan_state_banner state={@scan_state} />
            <%!-- Finding Filters Bar --%>
            <div class="flex flex-col sm:flex-row items-center justify-between gap-3 mb-6">
              <%!-- Search Input --%>
              <div class="relative w-full sm:w-72">
                <.icon
                  name="hero-magnifying-glass"
                  class="w-4 h-4 text-(--muted) absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none"
                />
                <input
                  type="text"
                  placeholder="Filter findings by title, package, path…"
                  value={@search_query}
                  phx-keyup="search"
                  phx-debounce="150"
                  class="input-line w-full pl-9"
                />
              </div>

              <%!-- Severity Pills --%>
              <div class="flex items-center gap-1.5 self-start sm:self-auto overflow-x-auto">
                <.severity_pill
                  label="All"
                  count={nil}
                  active={is_nil(@selected_severity)}
                  value="all"
                />
                <.severity_pill
                  label="Critical"
                  count={count_by_severity(searched_findings(assigns), "critical")}
                  active={@selected_severity == "critical"}
                  value="critical"
                  variant="critical"
                />
                <.severity_pill
                  label="High"
                  count={count_by_severity(searched_findings(assigns), "high")}
                  active={@selected_severity == "high"}
                  value="high"
                  variant="high"
                />
                <.severity_pill
                  label="Medium"
                  count={count_by_severity(searched_findings(assigns), "medium")}
                  active={@selected_severity == "medium"}
                  value="medium"
                  variant="medium"
                />
                <.severity_pill
                  label="Low"
                  count={count_by_severity(searched_findings(assigns), "low")}
                  active={@selected_severity == "low"}
                  value="low"
                  variant="low"
                />
                <.severity_pill
                  label="Info"
                  count={count_by_severity(searched_findings(assigns), "info")}
                  active={@selected_severity == "info"}
                  value="info"
                  variant="info"
                />
              </div>
            </div>

            <% displayed_findings = filtered_findings(assigns) %>

            <%= if displayed_findings == [] do %>
              <div class="card-line py-16 text-center">
                <.icon name="hero-check-badge" class="w-10 h-10 text-(--success) mx-auto mb-2" />
                <h3 class="text-sm font-medium text-(--text-strong)">No findings matched</h3>
                <p class="text-xs font-normal text-(--muted) mt-1 max-w-sm mx-auto">
                  <%= cond do %>
                    <% @search_query != "" || @selected_severity -> %>
                      No security findings match your active filters. Try clearing the filter or search query.
                    <% @scan_state.kind != :complete -> %>
                      No findings recorded. This is not a clean result. See the scan status above.
                    <% true -> %>
                      No security issues detected for this category in the latest completed audit.
                  <% end %>
                </p>
              </div>
            <% else %>
              <div class="space-y-3">
                <%= for finding <- displayed_findings do %>
                  <.finding_card finding={finding} />
                <% end %>
              </div>
            <% end %>
        <% end %>

        <%!-- Finding Detail Modal --%>
        <DomainModals.finding_detail_modal :if={@selected_finding} finding={@selected_finding} />
      </div>
    </Layouts.section_shell>
    """
  end

  # ─── Functional Components ─────────────────────────────────────────────────

  attr :label, :string, required: true
  attr :count, :any, default: nil
  attr :active, :boolean, default: false
  attr :value, :string, required: true
  attr :variant, :string, default: "default"

  defp severity_pill(assigns) do
    ~H"""
    <RavnerWeb.DS.toggle active={@active} phx-click="filter_severity" phx-value-severity={@value}>
      {@label}
      <%= if @count do %>
        <span class="tabular-nums">({@count})</span>
      <% end %>
    </RavnerWeb.DS.toggle>
    """
  end

  attr :finding, :map, required: true

  defp finding_card(assigns) do
    ~H"""
    <div
      id={"finding-#{@finding.id}"}
      class="card-line p-4 hover:border-(--border) transition-colors cursor-pointer"
      phx-click="select_finding"
      phx-value-id={@finding.id}
    >
      <div class="flex items-start justify-between gap-3">
        <div class="min-w-0 flex-1">
          <div class="flex items-center gap-2 mb-1 flex-wrap">
            <span class={[
              "text-xs px-2 py-0.5 rounded font-semibold",
              @finding.severity == "critical" &&
                "bg-(--danger-soft) text-(--danger) border border-(--danger)",
              @finding.severity == "high" &&
                "bg-(--warning-soft) text-(--warning) border border-(--warning)",
              @finding.severity == "medium" &&
                "bg-(--warning-soft) text-(--warning) border border-(--warning)",
              @finding.severity == "low" && "bg-(--info-soft) text-(--info) border border-(--info)",
              @finding.severity == "info" &&
                "bg-(--surface-muted) text-(--muted) border border-(--border)"
            ]}>
              {@finding.severity}
            </span>

            <%= if category_label(@finding) do %>
              <span class="text-xs px-1.5 py-0.5 rounded bg-(--surface-muted) text-(--muted) font-mono">
                {category_label(@finding)}
              </span>
            <% end %>

            <span class="text-xs font-medium text-(--text-strong) hover:text-(--info) transition-colors">
              {@finding.title}
            </span>
          </div>

          <p class="text-xs text-(--muted) font-mono font-normal truncate mt-0.5">
            {@finding.target}
          </p>

          <%= if history = @finding.detail && @finding.detail["history"] do %>
            <p class="text-2xs text-(--muted) mt-0.5">
              {history_label(history)}
            </p>
          <% end %>

          <%= if @finding.detail && is_map(@finding.detail) do %>
            <% detail = @finding.detail %>
            <%= if detail["description"] || detail["summary"] do %>
              <p class="text-xs text-(--muted) font-normal mt-2 line-clamp-2 leading-relaxed">
                {detail["description"] || detail["summary"]}
              </p>
            <% end %>

            <%= if detail["evidence"] do %>
              <div class="mt-2 bg-(--surface-muted) border border-(--border) rounded px-2.5 py-1.5 font-mono text-2xs text-(--muted) truncate">
                <span class="text-(--muted) font-sans mr-1">Evidence:</span>
                {detail["evidence"]}
              </div>
            <% end %>
          <% end %>
        </div>

        <div class="shrink-0 flex items-center text-(--muted) hover:text-(--muted) pt-1">
          <.icon name="hero-chevron-right" class="w-4 h-4" />
        </div>
      </div>
    </div>
    """
  end

  attr :latest_breach_scan, :map, default: nil
  attr :findings, :list, default: []
  attr :domain, :map, required: true

  defp breach_intelligence_tab(assigns) do
    raw_stats =
      if assigns.latest_breach_scan && assigns.latest_breach_scan.raw_output do
        case Jason.decode(assigns.latest_breach_scan.raw_output) do
          {:ok, stats} -> stats
          _ -> %{}
        end
      else
        %{}
      end

    assigns = assign(assigns, :stats, raw_stats)

    ~H"""
    <div class="space-y-6">
      <div class="card-line p-6">
        <div class="flex items-start justify-between gap-4 mb-4">
          <div>
            <h3 class="text-base font-normal text-(--text-strong)">
              Dark Web Infostealer & Compromised Credential Intelligence
            </h3>
            <p class="text-xs text-(--muted) font-normal mt-1">
              Active infostealer malware logs (RedLine, Lumma, Vidar, Racoon) collected from cybercriminal networks via Hudson Rock OSINT.
            </p>
          </div>
          <%= if @latest_breach_scan do %>
            <span class="text-xs font-mono text-(--muted)">
              Scanned {Calendar.strftime(
                @latest_breach_scan.completed_at || @latest_breach_scan.inserted_at,
                "%Y-%m-%d %H:%M"
              )}
            </span>
          <% end %>
        </div>

        <%= if @stats != %{} do %>
          <div class="grid grid-cols-1 md:grid-cols-3 gap-4 mb-6">
            <div class="bg-(--surface-muted) rounded-lg p-4 border border-(--border)">
              <span class="text-xs text-(--muted) block mb-1">
                Heat Status
              </span>
              <div class="flex items-center gap-2">
                <span class={[
                  "text-xs font-medium px-2 py-0.5 rounded border inline-flex items-center gap-1",
                  @stats["heat"] == "hot" && "bg-(--danger-soft) text-(--danger) border-(--danger)",
                  @stats["heat"] == "recent" &&
                    "bg-(--warning-soft) text-(--warning) border-(--warning)",
                  @stats["heat"] == "historical" &&
                    "bg-(--surface-muted) text-(--muted) border-(--border)",
                  @stats["heat"] == "clean" &&
                    "bg-(--success-soft) text-(--success) border-(--success)"
                ]}>
                  <%= if @stats["heat"] == "hot" do %>
                    <.icon name="hero-fire" class="w-3.5 h-3.5 text-(--danger)" />
                  <% end %>
                  {@stats["heat_label"] || String.upcase(@stats["heat"] || "clean")}
                </span>
              </div>
            </div>

            <div class="bg-(--surface-muted) rounded-lg p-4 border border-(--border)">
              <span class="text-xs text-(--muted) block mb-1">
                Compromised Employees
              </span>
              <span class="text-2xl font-normal text-(--text-strong) font-mono">
                {@stats["employees"] || 0}
              </span>
              <span class="text-xs text-(--muted) block mt-1">
                Direct corporate email addresses in malware logs
              </span>
            </div>

            <div class="bg-(--surface-muted) rounded-lg p-4 border border-(--border)">
              <span class="text-xs text-(--muted) block mb-1">
                Compromised Users / Clients
              </span>
              <span class="text-2xl font-normal text-(--text-strong) font-mono">
                {@stats["users"] || 0}
              </span>
              <span class="text-xs text-(--muted) block mt-1">
                Clients whose machines were infected with stealers
              </span>
            </div>
          </div>

          <%= if @stats["stealer_families"] && @stats["stealer_families"] != [] do %>
            <div class="mb-4">
              <h4 class="text-xs font-medium text-(--muted) mb-2">
                Detected Infostealer Malware Families:
              </h4>
              <div class="flex flex-wrap gap-1.5">
                <%= for family <- @stats["stealer_families"] do %>
                  <span class="bg-(--danger-soft) text-(--danger) border border-(--danger) px-2 py-0.5 rounded text-xs font-mono">
                    {family}
                  </span>
                <% end %>
              </div>
            </div>
          <% end %>

          <%= if @stats["targeted_urls"] && @stats["targeted_urls"] != [] do %>
            <div>
              <h4 class="text-xs font-medium text-(--muted) mb-2">
                Compromised Corporate Portals & URLs:
              </h4>
              <div class="space-y-1">
                <%= for url <- @stats["targeted_urls"] do %>
                  <div class="bg-(--surface-muted) border border-(--border) px-3 py-1.5 rounded font-mono text-xs text-(--muted) truncate">
                    {url}
                  </div>
                <% end %>
              </div>
            </div>
          <% end %>
        <% else %>
          <div class="py-8 text-center text-(--muted) font-normal text-xs">
            No dark web intelligence scan has been run yet for {@domain.name}. Click "Check Dark Web Leaks" above to check.
          </div>
        <% end %>
      </div>

      <%!-- Findings list for breach scan --%>
      <%= if @findings != [] do %>
        <div class="space-y-3">
          <h4 class="text-xs font-medium text-(--muted)">
            Breach Findings ({length(@findings)})
          </h4>
          <%= for finding <- @findings do %>
            <.finding_card finding={finding} />
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end

  attr :scans, :list, default: []

  defp scan_history_tab(assigns) do
    ~H"""
    <div class="card-line overflow-hidden">
      <table class="w-full text-xs text-left">
        <thead class="bg-(--surface-muted) text-(--muted) text-xs border-b border-(--border)">
          <tr>
            <th class="py-3 px-4">Tool</th>
            <th class="py-3 px-4">Status</th>
            <th class="py-3 px-4">Findings</th>
            <th class="py-3 px-4">Started At</th>
            <th class="py-3 px-4">Summary</th>
          </tr>
        </thead>
        <tbody class="divide-y divide-(--border) font-normal">
          <%= for scan <- @scans do %>
            <tr class="hover:bg-(--surface-muted)">
              <td class="py-3 px-4 font-mono font-medium text-(--text-strong)">
                {scan_tool_title(scan.tool)}
              </td>
              <td class="py-3 px-4">
                <span class={[
                  "text-xs px-2 py-0.5 rounded font-semibold",
                  scan.status == "completed" && "bg-(--success-soft) text-(--success)",
                  scan.status == "running" && "bg-(--warning-soft) text-(--warning)",
                  scan.status == "failed" && "bg-(--danger-soft) text-(--danger)"
                ]}>
                  {scan.status}
                </span>
              </td>
              <td class="py-3 px-4 font-mono font-medium">
                {if Ecto.assoc_loaded?(scan.findings), do: length(scan.findings), else: "—"}
              </td>
              <td class="py-3 px-4 text-(--muted) font-mono text-2xs">
                {if scan.started_at,
                  do: Calendar.strftime(scan.started_at, "%Y-%m-%d %H:%M:%S"),
                  else: "—"}
              </td>
              <td class="py-3 px-4 text-(--muted) truncate max-w-xs">
                {scan.summary || scan.error_message || "—"}
              </td>
            </tr>
          <% end %>
        </tbody>
      </table>
    </div>
    """
  end

  # ─── Data Helpers ──────────────────────────────────────────────────────────

  defp load_report_data(socket, domain_id) do
    latest_sec = SecurityScans.latest_security_scan(domain_id)
    latest_breach = SecurityScans.latest_breach_scan(domain_id)
    running = SecurityScans.running_scan(domain_id)
    past_scans = SecurityScans.list_scans_for_domain(domain_id)

    resolved_repos = Inventory.resolve_repositories_for_domain_with_source(socket.assigns.domain)

    all_findings =
      socket.assigns.domain
      |> SecurityScans.unified_findings_for_domain()
      |> Ravner.SecurityScans.FindingHistory.annotate(socket.assigns.domain.id)

    by_tab = Enum.group_by(all_findings, &finding_tab/1)

    severity_counts = compute_severity_counts(all_findings)

    scan_state =
      scan_state(
        SecurityScans.latest_surface_attempt(domain_id),
        SecurityScans.scan_coverage_summary(domain_id),
        latest_sec,
        resolved_repos
      )

    socket
    |> assign(:scan_state, scan_state)
    |> assign(:resolved_repositories, resolved_repos)
    |> assign(
      :unassigned_repos,
      SecurityScans.unassigned_repository_summary(socket.assigns.domain)
    )
    |> assign(:latest_security_scan, latest_sec)
    |> assign(:latest_breach_scan, latest_breach)
    |> assign(:running_scan, running)
    |> assign(:past_scans, past_scans)
    |> assign(:all_findings, all_findings)
    |> assign(:cve_findings, Map.get(by_tab, :cves, []))
    |> assign(:exposure_findings, Map.get(by_tab, :exposures, []))
    |> assign(:tls_header_findings, Map.get(by_tab, :tls_headers, []))
    |> assign(:port_findings, Map.get(by_tab, :ports, []))
    |> assign(:breach_findings, Map.get(by_tab, :breach, []))
    |> assign(:severity_counts, severity_counts)
  end

  # What the report can honestly say about the domain. Empty findings mean "clean" only when
  # the latest completed scan is complete and every attached repository has been scanned.
  defp scan_state(attempt, summary, latest_sec, resolved_repos) do
    unscanned =
      for %{repository: repo} <- resolved_repos,
          is_nil(repo.last_scanned_at),
          do: "repository not scanned: #{repo.url}"

    cond do
      attempt && attempt.status == "failed" ->
        error = if attempt.error_message, do: ": #{attempt.error_message}", else: ""

        %{
          kind: :failed,
          gaps: ["latest scan failed#{error}" | unscanned],
          has_results: latest_sec != nil
        }

      is_nil(summary) ->
        %{kind: :not_scanned, gaps: unscanned, has_results: false}

      summary.reliability != "complete" ->
        %{kind: :partial, gaps: summary.gaps ++ unscanned, has_results: true}

      unscanned != [] ->
        %{kind: :partial, gaps: unscanned, has_results: true}

      true ->
        %{kind: :complete, gaps: [], has_results: true}
    end
  end

  attr :state, :map, required: true

  defp scan_state_banner(assigns) do
    ~H"""
    <div
      :if={@state.kind != :complete}
      class="card-line mb-4 p-4 border border-(--border) rounded-lg"
      data-scan-state={@state.kind}
    >
      <h3 class="text-sm font-medium text-(--text-strong)">
        {scan_state_title(@state.kind)}
      </h3>
      <p class="text-xs font-normal text-(--muted) mt-1">
        {scan_state_body(@state)}
      </p>
      <ul :if={@state.gaps != []} class="text-xs text-(--muted) mt-2 list-disc pl-5">
        <li :for={gap <- @state.gaps}>{gap}</li>
      </ul>
    </div>
    """
  end

  defp scan_state_title(:not_scanned), do: "Not scanned yet"
  defp scan_state_title(:failed), do: "Latest scan failed"
  defp scan_state_title(:partial), do: "Incomplete scan"

  defp scan_state_body(%{kind: :not_scanned}),
    do: "No scan has completed for this domain. An empty list is not a clean result."

  defp scan_state_body(%{kind: :failed, has_results: true}),
    do: "The results below are from the last completed scan. The current state is unknown."

  defp scan_state_body(%{kind: :failed}),
    do: "No scan has completed for this domain. The current state is unknown."

  defp scan_state_body(%{kind: :partial}),
    do: "Some checks did not run or could not be verified. Empty results do not mean clean."

  defp compute_severity_counts(findings) do
    counts = Enum.frequencies_by(findings, & &1.severity)

    %{
      critical: Map.get(counts, "critical", 0),
      high: Map.get(counts, "high", 0),
      medium: Map.get(counts, "medium", 0),
      low: Map.get(counts, "low", 0),
      info: Map.get(counts, "info", 0)
    }
  end

  defp current_tab_findings(assigns) do
    case assigns.active_tab do
      :cves -> assigns.cve_findings
      :exposures -> assigns.exposure_findings
      :tls_headers -> assigns.tls_header_findings
      :ports -> assigns.port_findings
      :breach -> assigns.breach_findings
      _ -> assigns.all_findings
    end
  end

  defp filtered_findings(assigns) do
    severity = assigns.selected_severity

    assigns
    |> searched_findings()
    |> Enum.filter(&(is_nil(severity) or &1.severity == severity))
  end

  # The current tab narrowed by the search box. The severity pills count these.
  defp searched_findings(assigns) do
    query = String.downcase(String.trim(assigns.search_query))

    assigns
    |> current_tab_findings()
    |> Enum.filter(fn f ->
      if query == "" do
        true
      else
        title_match = String.contains?(String.downcase(f.title || ""), query)
        target_match = String.contains?(String.downcase(f.target || ""), query)

        detail_match =
          if is_map(f.detail) do
            String.contains?(String.downcase(inspect(f.detail)), query)
          else
            false
          end

        title_match or target_match or detail_match
      end
    end)
  end

  defp count_by_severity(findings, severity) do
    Enum.count(findings, &(&1.severity == severity))
  end

  # Each finding belongs to exactly one tab. Whatever no other tab claims, such as a
  # nuclei result, is a vulnerability.
  defp finding_tab(finding) do
    cond do
      breach_finding?(finding) -> :breach
      port_finding?(finding) -> :ports
      tls_header_finding?(finding) -> :tls_headers
      exposure_finding?(finding) -> :exposures
      true -> :cves
    end
  end

  defp cve_finding?(finding) do
    detail = finding.detail || %{}

    detail["source"] in ["osv.dev", "osv_cve", "repo_sca"] or
      String.contains?(finding.title, "CVE-") or
      String.contains?(finding.title, "GHSA-")
  end

  defp exposure_finding?(finding) do
    detail = finding.detail || %{}

    detail["source"] in ["curated_probes", "repo_secrets"] or
      detail["category"] in [
        "secrets",
        "source_leak",
        "actuator",
        "debug_panel",
        "backup",
        "logs",
        "infrastructure",
        "api_docs",
        "metadata",
        "admin_panel"
      ]
  end

  defp tls_header_finding?(finding) do
    detail = finding.detail || %{}

    detail["source"] in ~w(tls_audit headers_audit mail_audit alias_audit security_txt) or
      detail["header"] != nil or
      detail["protocol"] != nil
  end

  defp port_finding?(finding) do
    detail = finding.detail || %{}

    detail["source"] == "port_probe" or
      detail["port"] != nil or
      (String.contains?(finding.title, "Exposed ") and detail["service"] != nil)
  end

  defp breach_finding?(finding) do
    detail = finding.detail || %{}

    detail["source"] in ["breach_lookup", "hudson_rock"] or
      detail["heat"] != nil or
      detail["stealer_families"] != nil
  end

  defp category_label(finding) do
    detail = finding.detail || %{}

    cond do
      detail["source"] == "repo_sca" ->
        "Repo SCA"

      detail["source"] == "repo_secrets" ->
        "Repo Secret"

      cve_finding?(finding) ->
        "CVE"

      exposure_finding?(finding) ->
        detail["category"] || "Exposure"

      tls_header_finding?(finding) ->
        configuration_label(detail["source"])

      port_finding?(finding) ->
        "Port"

      breach_finding?(finding) ->
        "Dark Web"

      true ->
        nil
    end
  end

  # "Seen" rather than "open": a problem older than the history shows the day it was recorded.
  defp history_label(%{first_seen_at: first, returned_at: returned}) do
    since = returned || first
    days = Date.diff(Date.utc_today(), DateTime.to_date(since))
    verb = if returned, do: "Came back", else: "First seen"
    age = if days == 1, do: "1 day ago", else: "#{days} days ago"

    "#{verb} #{Calendar.strftime(since, "%d %b %Y")} (#{if days == 0, do: "today", else: age})"
  end

  defp configuration_label("tls_audit"), do: "TLS"
  defp configuration_label("mail_audit"), do: "Mail"
  defp configuration_label("alias_audit"), do: "DNS alias"
  defp configuration_label("security_txt"), do: "Policy"
  defp configuration_label(_), do: "Header"

  defp scan_tool_title("light_scan"), do: "Lightweight Scan"
  defp scan_tool_title("repo_sca"), do: "Repository Dependency Scan (SCA)"
  defp scan_tool_title("security_scan"), do: "Deep Security Scan"
  defp scan_tool_title("breach_lookup"), do: "Dark Web Leak Scan"
  defp scan_tool_title("alias_check"), do: "DNS Alias Check"
  defp scan_tool_title("nuclei"), do: "Nuclei Scanner"
  defp scan_tool_title("naabu"), do: "Naabu Port Scanner"
  defp scan_tool_title(other), do: to_string(other)
end
