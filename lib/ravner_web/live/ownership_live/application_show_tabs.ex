defmodule RavnerWeb.OwnershipLive.ApplicationShowTabs do
  @moduledoc """
  Tab body components extracted from `RavnerWeb.OwnershipLive.ApplicationShow`:
  - `overview_tab/1`
  - `domains_tab/1`
  - `datastores_tab/1`
  - `services_tab/1`
  - `constraints_tab/1`
  - `architecture_tab/1`
  - `audit_tab/1`
  """

  alias Ravner.Governance.VersionActor

  use RavnerWeb, :html

  @doc "Renders the interactive Cytoscape + Dagre Topology Map tab."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, default: false
  attr :gap_tickets, :map, default: %{}
  attr :active_ticket_provider, :string, default: nil
  attr :topology_graph, :map, required: true
  attr :topology_layers, :list, required: true
  attr :topology_direction, :string, required: true
  attr :selected_node, :map, default: nil

  def topology_tab(assigns) do
    layer_defs = [
      {"governance", "Owners & Brand"},
      {"domains", "Domains"},
      {"infrastructure", "Infrastructure"},
      {"repositories", "Repositories"},
      {"dependencies", "Dependencies & SaaS"}
    ]

    assigns = assign(assigns, :layer_defs, layer_defs)

    ~H"""
    <div id="application-topology-panel" class="space-y-4">
      <%!-- Toolbar --%>
      <div class="flex flex-wrap items-center justify-between gap-3 border border-neutral-200 bg-white px-4 py-3 dark:border-neutral-700 dark:bg-neutral-800">
        <%!-- Layer toggles --%>
        <div class="flex flex-wrap items-center gap-1.5">
          <span class="text-3xs uppercase font-mono text-neutral-400 mr-1">Layers:</span>
          <button
            :for={{layer_id, label} <- @layer_defs}
            id={"topology-layer-#{layer_id}"}
            type="button"
            phx-click="topology_toggle_layer"
            phx-value-layer={layer_id}
            class={[
              "px-2.5 py-1 text-2xs font-medium border transition-colors cursor-pointer",
              layer_id in @topology_layers &&
                "bg-neutral-900 text-white border-neutral-900 dark:bg-neutral-100 dark:text-neutral-900 dark:border-neutral-100",
              layer_id not in @topology_layers &&
                "bg-white text-neutral-500 border-neutral-200 hover:border-neutral-400 dark:bg-neutral-900 dark:text-neutral-400 dark:border-neutral-700"
            ]}
          >
            {label}
          </button>
        </div>

        <%!-- Controls & Exports --%>
        <div class="flex flex-wrap items-center gap-1.5">
          <button
            id="topology-dir-lr"
            type="button"
            phx-click="topology_set_direction"
            phx-value-direction="LR"
            class={[
              "px-2 py-1 text-2xs font-mono border cursor-pointer",
              @topology_direction == "LR" &&
                "bg-neutral-100 text-neutral-900 border-neutral-400 dark:bg-neutral-700 dark:text-white",
              @topology_direction != "LR" &&
                "text-neutral-500 border-neutral-200 dark:border-neutral-700"
            ]}
          >
            LR
          </button>
          <button
            id="topology-dir-tb"
            type="button"
            phx-click="topology_set_direction"
            phx-value-direction="TB"
            class={[
              "px-2 py-1 text-2xs font-mono border cursor-pointer",
              @topology_direction == "TB" &&
                "bg-neutral-100 text-neutral-900 border-neutral-400 dark:bg-neutral-700 dark:text-white",
              @topology_direction != "TB" &&
                "text-neutral-500 border-neutral-200 dark:border-neutral-700"
            ]}
          >
            TB
          </button>
          <button
            id="topology-zoom-out"
            type="button"
            phx-click="topology_zoom_out"
            class="px-2 py-1 text-2xs font-mono border border-neutral-200 hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700 cursor-pointer"
            title="Zoom out"
          >
            &minus;
          </button>
          <button
            id="topology-zoom-in"
            type="button"
            phx-click="topology_zoom_in"
            class="px-2 py-1 text-2xs font-mono border border-neutral-200 hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700 cursor-pointer"
            title="Zoom in"
          >
            +
          </button>
          <button
            id="topology-fit-btn"
            type="button"
            phx-click="topology_fit"
            class="px-2.5 py-1 text-2xs font-mono border border-neutral-200 hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700 cursor-pointer"
          >
            Fit
          </button>

          <span class="mx-1 text-neutral-200 dark:text-neutral-700">|</span>

          <button
            id="topology-export-d2"
            type="button"
            phx-click="topology_export_d2"
            class="px-2.5 py-1 text-2xs font-mono border border-neutral-200 hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700 cursor-pointer"
          >
            Export D2
          </button>
          <button
            id="topology-export-mermaid"
            type="button"
            phx-click="topology_export_mermaid"
            class="px-2.5 py-1 text-2xs font-mono border border-neutral-200 hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700 cursor-pointer"
          >
            Mermaid
          </button>
          <button
            id="topology-export-png"
            type="button"
            phx-click="topology_export_png"
            class="px-2.5 py-1 text-2xs font-mono border border-neutral-200 hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700 cursor-pointer"
          >
            PNG
          </button>
        </div>
      </div>

      <%!-- Canvas + Inspector Grid --%>
      <div class="grid grid-cols-1 lg:grid-cols-4 gap-4">
        <div class="lg:col-span-3 space-y-2">
          <div
            id="topology-graph-canvas"
            phx-hook="TopologyGraph"
            phx-update="ignore"
            data-graph={Jason.encode!(@topology_graph)}
            data-layers={Jason.encode!(@topology_layers)}
            data-direction={@topology_direction}
            class="w-full h-[560px] border border-neutral-200 bg-white dark:border-neutral-700 dark:bg-neutral-900"
          >
          </div>
          <div class="flex flex-wrap items-center justify-between gap-2 text-2xs text-neutral-400 font-mono">
            <span>
              Nodes: {@topology_graph.stats.nodes_count} &middot; Edges: {@topology_graph.stats.edges_count} &middot; Click any node to highlight Blast Radius
            </span>
            <div class="flex items-center gap-3">
              <span class="inline-flex items-center gap-1">
                <span class="w-2 h-2 rounded-full bg-red-600"></span> Critical / Down
              </span>
              <span class="inline-flex items-center gap-1">
                <span class="w-2 h-2 rounded-full bg-amber-500"></span> Warning / Gap
              </span>
              <span class="inline-flex items-center gap-1">
                <span class="w-2 h-2 rounded-full bg-emerald-600"></span> Healthy
              </span>
            </div>
          </div>
        </div>

        <%!-- Right Inspector & Readiness Sidebar --%>
        <div class="space-y-4">
          <div
            id="topology-node-inspector"
            class="border border-neutral-200 bg-white p-4 dark:border-neutral-700 dark:bg-neutral-800"
          >
            <div class="text-3xs uppercase font-mono tracking-widest text-neutral-400 mb-2">
              Node Inspector
            </div>
            <%= if @selected_node do %>
              <div class="space-y-2">
                <div class="flex items-center justify-between gap-2">
                  <span class="text-4xs uppercase font-mono px-1.5 py-0.5 rounded bg-neutral-100 text-neutral-600 dark:bg-neutral-700 dark:text-neutral-300">
                    {@selected_node.kind}
                  </span>
                  <span class={[
                    "text-4xs uppercase font-mono px-1.5 py-0.5 rounded",
                    @selected_node.status == "critical" &&
                      "bg-red-50 text-red-700 dark:bg-red-950 dark:text-red-300",
                    @selected_node.status == "warning" &&
                      "bg-amber-50 text-amber-700 dark:bg-amber-950 dark:text-amber-300",
                    @selected_node.status == "healthy" &&
                      "bg-emerald-50 text-emerald-700 dark:bg-emerald-950 dark:text-emerald-300",
                    @selected_node.status == "neutral" &&
                      "bg-neutral-100 text-neutral-500 dark:bg-neutral-700 dark:text-neutral-400"
                  ]}>
                    {@selected_node.status}
                  </span>
                </div>
                <h3 class="text-sm font-medium text-neutral-900 dark:text-neutral-100 break-words">
                  {@selected_node.label}
                </h3>
                <p class="text-xs text-neutral-500">{@selected_node.subtitle}</p>

                <dl class="pt-2 border-t border-neutral-100 dark:border-neutral-700 space-y-1 text-2xs">
                  <%= for {k, v} <- (@selected_node.meta || %{}), not is_nil(v) and v != "" do %>
                    <div class="flex justify-between gap-2">
                      <dt class="text-neutral-400 font-mono">{k}</dt>
                      <dd class="text-neutral-700 dark:text-neutral-300 text-right truncate max-w-[160px]">
                        {to_string(v)}
                      </dd>
                    </div>
                  <% end %>
                </dl>

                <%= if @selected_node.href do %>
                  <div class="pt-2">
                    <.link
                      navigate={@selected_node.href}
                      class="inline-flex items-center gap-1 text-xs font-medium text-neutral-900 hover:underline dark:text-neutral-100"
                    >
                      Open resource &rarr;
                    </.link>
                  </div>
                <% end %>
              </div>
            <% else %>
              <p class="text-xs font-light text-neutral-400">
                Click any node on the canvas to inspect metadata, open its page, and highlight its connected Blast Radius.
              </p>
            <% end %>
          </div>

          <%!-- Readiness Gaps --%>
          <div
            id="topology-readiness-panel"
            class="border border-neutral-200 bg-white p-4 dark:border-neutral-700 dark:bg-neutral-800"
          >
            <div class="flex items-center justify-between mb-2">
              <span class="text-3xs uppercase font-mono tracking-widest text-neutral-400">
                Readiness Gaps
              </span>
              <span class="text-2xs font-mono text-neutral-500">
                {length(@topology_graph.readiness_gaps)}
              </span>
            </div>

            <%= if @topology_graph.readiness_gaps == [] do %>
              <p class="text-xs text-emerald-700 dark:text-emerald-300">
                No governance or operational readiness gaps detected.
              </p>
            <% else %>
              <ul class="space-y-2">
                <li
                  :for={gap <- @topology_graph.readiness_gaps}
                  id={"readiness-gap-#{gap.code}"}
                  class={[
                    "p-2.5 text-2xs border-l-2 space-y-1.5",
                    gap.severity == "critical" &&
                      "border-red-500 bg-red-50/70 text-red-800 dark:bg-red-950/30 dark:text-red-300",
                    gap.severity != "critical" &&
                      "border-amber-500 bg-amber-50/70 text-amber-800 dark:bg-amber-950/30 dark:text-amber-300"
                  ]}
                >
                  <div>{gap.message}</div>
                  <%= if @can_manage? do %>
                    <div class="flex flex-wrap items-center gap-2 pt-1">
                      <.link
                        navigate={
                          ~p"/admin/risk-exceptions?#{%{target_type: "application", target_id: @app.id, finding_ref: gap.code, title: gap.message}}"
                        }
                        class="text-3xs font-mono uppercase tracking-wider px-1.5 py-0.5 border border-current/30 hover:bg-white/60 dark:hover:bg-neutral-900/40 transition-colors"
                      >
                        Accept Risk
                      </.link>
                      <%= if ticket = Map.get(@gap_tickets, gap.code) do %>
                        <a
                          href={ticket.external_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          class="text-3xs font-mono uppercase tracking-wider px-1.5 py-0.5 border border-emerald-400/60 bg-emerald-50/80 text-emerald-800 dark:bg-emerald-950/50 dark:text-emerald-300 inline-flex items-center gap-1"
                        >
                          {ticket.external_key}
                          <.icon name="hero-arrow-top-right-on-square" class="w-2.5 h-2.5" />
                        </a>
                      <% else %>
                        <%= if @active_ticket_provider do %>
                          <button
                            type="button"
                            phx-click="create_gap_ticket"
                            phx-value-code={gap.code}
                            phx-value-message={gap.message}
                            class="text-3xs font-mono uppercase tracking-wider px-1.5 py-0.5 border border-current/30 hover:bg-white/60 dark:hover:bg-neutral-900/40 transition-colors cursor-pointer"
                          >
                            Create {String.upcase(@active_ticket_provider)} Ticket
                          </button>
                        <% end %>
                      <% end %>
                    </div>
                  <% end %>
                </li>
              </ul>
            <% end %>
          </div>
        </div>
      </div>
    </div>
    """
  end

  @doc "Renders the application Overview tab (hosting, network, compliance notes, documentation links)."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, default: false

  def overview_tab(assigns) do
    ~H"""
    <div class="grid grid-cols-1 md:grid-cols-2 gap-8">
      <%!-- Technical & Deployment Info --%>
      <div class="border border-neutral-200 bg-white p-6 dark:border-neutral-700 dark:bg-neutral-800">
        <h3 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200 mb-4 border-b border-neutral-100 pb-2 dark:border-neutral-700 flex items-center justify-between">
          <span>Infrastructure & Hosting Environment</span>
          <span class="text-3xs font-mono text-neutral-400">Node</span>
        </h3>
        <%= if @app.hosting_environment do %>
          <div class="space-y-3">
            <div class="flex items-center justify-between text-sm">
              <span class="text-neutral-500">Provider</span>
              <span class="font-medium text-neutral-900 dark:text-neutral-100 uppercase font-mono text-xs">
                {@app.hosting_environment.provider}
              </span>
            </div>
            <div class="flex items-center justify-between text-sm">
              <span class="text-neutral-500">Environment Node</span>
              <span class="font-normal text-neutral-900 dark:text-neutral-100">
                {@app.hosting_environment.name}
              </span>
            </div>
            <div class="flex items-center justify-between text-sm">
              <span class="text-neutral-500">Region</span>
              <span class="font-mono text-xs text-neutral-700 dark:text-neutral-300">
                {@app.hosting_environment.region || "Global / Multi-region"}
              </span>
            </div>
            <div class="flex items-center justify-between text-sm">
              <span class="text-neutral-500">Classification</span>
              <span class="text-xs font-mono px-2 py-0.5 rounded bg-neutral-100 text-neutral-700 dark:bg-neutral-700 dark:text-neutral-300">
                {@app.hosting_environment.environment_type}
              </span>
            </div>
          </div>
        <% else %>
          <div class="py-6 text-center text-xs text-neutral-400 italic">
            No hosting environment configured.
          </div>
        <% end %>
      </div>

      <%!-- Network & Ingress Access --%>
      <div class="border border-neutral-200 bg-white p-6 dark:border-neutral-700 dark:bg-neutral-800">
        <h3 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200 mb-4 border-b border-neutral-100 pb-2 dark:border-neutral-700 flex items-center justify-between">
          <span>Network Boundary & Ingress</span>
          <span class="text-3xs font-mono text-neutral-400">Perimeter</span>
        </h3>
        <%= if @app.network_access do %>
          <div class="space-y-3">
            <div class="flex items-center justify-between text-sm">
              <span class="text-neutral-500">Zone Name</span>
              <span class="font-normal text-neutral-900 dark:text-neutral-100">
                {@app.network_access.name}
              </span>
            </div>
            <div class="flex items-center justify-between text-sm">
              <span class="text-neutral-500">Access Level</span>
              <span class="text-xs font-mono uppercase px-2 py-0.5 rounded bg-neutral-100 text-neutral-700 dark:bg-neutral-700 dark:text-neutral-300">
                {@app.network_access.access_level}
              </span>
            </div>
            <div class="flex items-center justify-between text-sm">
              <span class="text-neutral-500">Exposure</span>
              <span class="font-mono text-xs text-neutral-700 dark:text-neutral-300">
                {@app.network_access.exposure || "Public Ingress"}
              </span>
            </div>
          </div>
        <% else %>
          <div class="py-6 text-center text-xs text-neutral-400 italic">
            No dedicated network access boundary specified.
          </div>
        <% end %>
      </div>

      <%!-- Notes & Architecture Context --%>
      <div class="col-span-1 md:col-span-2 border border-neutral-200 bg-white p-6 dark:border-neutral-700 dark:bg-neutral-800">
        <h3 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200 mb-3 border-b border-neutral-100 pb-2 dark:border-neutral-700">
          Architecture & Compliance Notes
        </h3>
        <%= if @app.notes && @app.notes != "" do %>
          <p class="text-xs font-light text-neutral-600 dark:text-neutral-300 whitespace-pre-line leading-relaxed">
            {@app.notes}
          </p>
        <% else %>
          <p class="text-xs text-neutral-400 italic font-light">
            No technical notes or regulatory constraints entered for this workload yet.
          </p>
        <% end %>
      </div>

      <%!-- Documentation & Reference Links (Confluence, Runbooks, Architecture — ADR 0013) --%>
      <div
        id="app-documentation-card"
        class="col-span-1 md:col-span-2 border border-neutral-200 bg-white p-6 dark:border-neutral-700 dark:bg-neutral-800 space-y-4"
      >
        <div class="flex items-center justify-between gap-3 border-b border-neutral-100 pb-3 dark:border-neutral-700">
          <div>
            <h3 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
              Documentation & Reference Links
            </h3>
            <p class="text-2xs text-neutral-400 mt-0.5">
              Confluence spaces, deployment runbooks, architecture diagrams, and API specs.
            </p>
          </div>
          <.synergy_button
            :if={@can_manage?}
            id="btn-open-add-doc-link"
            variant={:filled}
            size={:xs}
            phx-click="open_add_doc_link"
          >
            <.icon name="hero-plus" class="w-3.5 h-3.5" /> Add Link
          </.synergy_button>
        </div>

        <%= if @app.custody_notes && @app.custody_notes != "" do %>
          <div class="text-2xs text-neutral-500 dark:text-neutral-400">
            <span class="uppercase font-mono text-3xs text-neutral-400">Code custody:</span>
            <span class="font-medium text-neutral-700 dark:text-neutral-200 ml-1">
              {@app.code_custody} — {@app.custody_notes}
            </span>
          </div>
        <% end %>

        <%= if (@app.documentation_links || []) == [] do %>
          <p class="text-xs text-neutral-400 italic font-light">
            No documentation links attached yet.
          </p>
        <% else %>
          <div
            id="app-documentation-links-list"
            class="divide-y divide-neutral-100 dark:divide-neutral-700 border border-neutral-100 dark:border-neutral-700"
          >
            <div
              :for={link <- @app.documentation_links}
              id={"doc-link-#{link.id}"}
              class="p-3 flex items-center justify-between gap-3"
            >
              <div class="min-w-0">
                <div class="flex items-center gap-2 flex-wrap">
                  <.synergy_badge tone={:neutral}>{link.kind}</.synergy_badge>
                  <a
                    href={link.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="text-xs font-medium text-neutral-900 dark:text-neutral-100 hover:underline inline-flex items-center gap-1"
                  >
                    {link.title}
                    <.icon name="hero-arrow-top-right-on-square" class="w-3 h-3 text-neutral-400" />
                  </a>
                </div>
                <div class="text-3xs font-mono text-neutral-400 truncate max-w-xl mt-0.5">
                  {link.url}
                </div>
              </div>
              <.synergy_button
                :if={@can_manage?}
                id={"btn-delete-doc-link-#{link.id}"}
                size={:xs}
                phx-click="delete_doc_link"
                phx-value-link_id={link.id}
              >
                Remove
              </.synergy_button>
            </div>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  @doc "Renders the Domains tab (domains served by the application)."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def domains_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex items-center justify-between">
        <div>
          <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
            Attached Domain Endpoints
          </h2>
          <p class="text-xs font-light text-neutral-400 mt-0.5">
            Public web hostnames routing traffic directly to this application workload.
          </p>
        </div>
        <%= if @can_manage? do %>
          <button
            type="button"
            phx-click="open_add_domain"
            id="btn-open-attach-domain"
            class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5"
          >
            <.icon name="hero-plus" class="w-3.5 h-3.5" /> Attach Domain
          </button>
        <% end %>
      </div>

      <%= if (@app.domains || []) == [] do %>
        <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
          <.icon name="hero-globe-alt" class="w-10 h-10 text-neutral-300 mx-auto mb-3" />
          <h4 class="text-sm font-light text-neutral-500 mb-1">No domains attached</h4>
          <p class="text-xs font-light text-neutral-400 max-w-sm mx-auto mb-4">
            Attach scanned domains to map them to this application workload.
          </p>
          <%= if @can_manage? do %>
            <button
              type="button"
              phx-click="open_add_domain"
              class="btn-line text-xs py-1.5 px-3"
            >
              Attach First Domain
            </button>
          <% end %>
        </div>
      <% else %>
        <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700">
          <%= for d <- @app.domains do %>
            <div class="p-4 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-700/50 transition-colors">
              <div class="flex items-center gap-3">
                <.icon name="hero-globe-alt" class="w-4 h-4 text-neutral-400" />
                <div>
                  <.link
                    navigate={~p"/domains/#{d.id}"}
                    class="text-sm font-medium text-neutral-900 dark:text-neutral-100 hover:underline"
                  >
                    {d.name}
                  </.link>
                  <div class="flex items-center gap-2 mt-0.5">
                    <span class="text-4xs uppercase font-mono px-1.5 py-0.2 rounded border bg-neutral-50 text-neutral-600 dark:bg-neutral-800 dark:text-neutral-400">
                      {d.lifecycle_state || "active"}
                    </span>
                    <%= if d.technical_status do %>
                      <span class="text-4xs uppercase font-mono px-1.5 py-0.2 rounded border bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950 dark:text-emerald-300 dark:border-emerald-800">
                        {d.technical_status}
                      </span>
                    <% end %>
                  </div>
                </div>
              </div>

              <div class="flex items-center gap-3">
                <.link
                  navigate={~p"/domains/#{d.id}"}
                  class="text-xs text-neutral-500 hover:text-neutral-800 dark:hover:text-neutral-200 font-light"
                >
                  View Details
                </.link>
                <%= if @can_manage? do %>
                  <button
                    type="button"
                    phx-click="detach_domain"
                    phx-value-domain_id={d.id}
                    data-confirm={"Detach #{d.name} from this application?"}
                    class="p-1 text-neutral-400 hover:text-red-600 transition-colors"
                    title="Detach Domain"
                  >
                    <.icon name="hero-x-mark" class="w-4 h-4" />
                  </button>
                <% end %>
              </div>
            </div>
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end

  @doc "Renders the Datastores tab."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def datastores_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex items-center justify-between">
        <div>
          <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
            Bound Datastores & Persistence Nodes
          </h2>
          <p class="text-xs font-light text-neutral-400 mt-0.5">
            Databases, caches, object storage, and search indexes leveraged by this workload.
          </p>
        </div>
        <%= if @can_manage? do %>
          <button
            type="button"
            phx-click="open_add_datastore"
            id="btn-open-add-datastore"
            class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5 text-emerald-600 border-emerald-200 hover:bg-emerald-50 dark:border-emerald-800 dark:hover:bg-emerald-950/40"
          >
            <.icon name="hero-plus" class="w-3.5 h-3.5" /> Add Datastore
          </button>
        <% end %>
      </div>

      <%= if (@app.datastores || []) == [] do %>
        <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
          <.icon name="hero-circle-stack" class="w-10 h-10 text-neutral-300 mx-auto mb-3" />
          <h4 class="text-sm font-light text-neutral-500 mb-1">No datastores provisioned</h4>
          <p class="text-xs font-light text-neutral-400 max-w-sm mx-auto mb-4">
            Bind PostgreSQL, Redis, S3, or MySQL persistence nodes to document compliance and data lineage.
          </p>
          <%= if @can_manage? do %>
            <button
              type="button"
              phx-click="open_add_datastore"
              class="btn-line text-xs py-1.5 px-3"
            >
              Provision Datastore
            </button>
          <% end %>
        </div>
      <% else %>
        <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
          <%= for ds <- @app.datastores do %>
            <div class="border border-neutral-200 bg-white p-5 dark:border-neutral-700 dark:bg-neutral-800 flex flex-col justify-between">
              <div>
                <div class="flex items-start justify-between gap-2 mb-2">
                  <span class="text-4xs uppercase font-mono px-1.5 py-0.5 rounded bg-blue-50 text-blue-700 border border-blue-200 dark:bg-blue-950 dark:text-blue-300 dark:border-blue-800">
                    {ds.store_type}
                  </span>
                  <%= if @can_manage? do %>
                    <button
                      type="button"
                      phx-click="delete_datastore"
                      phx-value-id={ds.id}
                      data-confirm={"Delete datastore #{ds.name}?"}
                      class="text-neutral-400 hover:text-red-600 transition-colors p-1"
                      title="Remove datastore"
                    >
                      <.icon name="hero-trash" class="w-3.5 h-3.5" />
                    </button>
                  <% end %>
                </div>
                <h4 class="text-base font-light text-neutral-900 dark:text-neutral-100">
                  {ds.name}
                </h4>
                <p class="text-xs font-mono text-neutral-400 mt-0.5">
                  Role: {ds.role}
                </p>
                <%= if ds.notes do %>
                  <p class="text-xs text-neutral-500 dark:text-neutral-400 mt-2 font-light">
                    {ds.notes}
                  </p>
                <% end %>
              </div>
              <div class="mt-4 pt-3 border-t border-neutral-100 dark:border-neutral-700 text-3xs text-neutral-400 flex items-center justify-between font-mono">
                <span>ID: #{ds.id}</span>
                <span>{ds.slug}</span>
              </div>
            </div>
          <% end %>
        </div>
      <% end %>

      <%!-- Network & Infrastructure Nodes --%>
      <div class="pt-6 border-t border-neutral-200 dark:border-neutral-800 space-y-4">
        <div class="flex items-center justify-between">
          <div>
            <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
              Network &amp; Infrastructure Nodes
            </h2>
            <p class="text-xs font-light text-neutral-400 mt-0.5">
              Load balancers, WAF/CDN edge layers, reverse proxies, VPN gateways, and message brokers in the request path.
            </p>
          </div>
          <%= if @can_manage? do %>
            <button
              type="button"
              phx-click="open_add_infrastructure_node"
              id="btn-open-add-infrastructure-node"
              class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5 text-purple-700 border-purple-200 hover:bg-purple-50 dark:text-purple-300 dark:border-purple-800 dark:hover:bg-purple-950/40"
            >
              <.icon name="hero-plus" class="w-3.5 h-3.5" /> Add Infrastructure Node
            </button>
          <% end %>
        </div>

        <%= if (@app.infrastructure_nodes || []) == [] do %>
          <div class="py-10 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <.icon name="hero-server-stack" class="w-8 h-8 text-neutral-300 mx-auto mb-2" />
            <h4 class="text-sm font-light text-neutral-500 mb-1">No infrastructure nodes mapped</h4>
            <p class="text-xs font-light text-neutral-400 max-w-md mx-auto">
              Register Load Balancers, WAF/CDN, VPN Gateways, or Message Brokers so they appear in the interactive Topology Map.
            </p>
          </div>
        <% else %>
          <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
            <%= for node <- @app.infrastructure_nodes do %>
              <div
                id={"infra-node-#{node.id}"}
                class="border border-neutral-200 bg-white p-5 dark:border-neutral-700 dark:bg-neutral-800 flex flex-col justify-between"
              >
                <div>
                  <div class="flex items-start justify-between gap-2 mb-2">
                    <div class="flex items-center gap-1.5">
                      <span class="text-4xs uppercase font-mono px-1.5 py-0.5 rounded bg-purple-50 text-purple-700 border border-purple-200 dark:bg-purple-950 dark:text-purple-300 dark:border-purple-800">
                        {Ravner.Inventory.InfrastructureNode.node_type_label(node.node_type)}
                      </span>
                      <span class="text-4xs uppercase font-mono px-1.5 py-0.5 rounded bg-neutral-100 text-neutral-600 dark:bg-neutral-700 dark:text-neutral-300">
                        {node.role}
                      </span>
                    </div>
                    <%= if @can_manage? do %>
                      <button
                        type="button"
                        id={"btn-delete-infra-node-#{node.id}"}
                        phx-click="delete_infrastructure_node"
                        phx-value-id={node.id}
                        data-confirm={"Remove infrastructure node #{node.name}?"}
                        class="text-neutral-400 hover:text-red-600 transition-colors p-1"
                        title="Remove infrastructure node"
                      >
                        <.icon name="hero-trash" class="w-3.5 h-3.5" />
                      </button>
                    <% end %>
                  </div>
                  <h4 class="text-base font-light text-neutral-900 dark:text-neutral-100">
                    {node.name}
                  </h4>
                  <%= if node.provider do %>
                    <p class="text-xs font-mono text-neutral-400 mt-0.5">
                      Provider: {node.provider}
                    </p>
                  <% end %>
                  <%= if node.endpoint do %>
                    <p class="text-2xs font-mono text-neutral-500 mt-1 truncate" title={node.endpoint}>
                      {node.endpoint}
                    </p>
                  <% end %>
                  <%= if node.notes do %>
                    <p class="text-xs text-neutral-500 dark:text-neutral-400 mt-2 font-light">
                      {node.notes}
                    </p>
                  <% end %>
                </div>
                <div class="mt-4 pt-3 border-t border-neutral-100 dark:border-neutral-700 text-3xs text-neutral-400 flex items-center justify-between font-mono">
                  <span>ID: #{node.id}</span>
                  <span>{node.slug}</span>
                </div>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  @doc "Renders the External Services tab."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true
  attr :upstream_deps, :list, default: []
  attr :downstream_deps, :list, default: []

  def services_tab(assigns) do
    ~H"""
    <div class="space-y-10">
      <%!-- 1. Internal Application Dependencies (Upstream & Downstream) --%>
      <div class="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div class="border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-900 p-5 space-y-4">
          <div class="flex items-center justify-between gap-2">
            <div>
              <h2 class="text-xs font-medium uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
                Depends On (Upstream Apps)
              </h2>
              <p class="text-2xs text-neutral-400 mt-0.5">
                Internal backends, headless CMS, ETL pipelines (e.g. Headless Magento, pim-plug).
              </p>
            </div>
            <.synergy_button
              :if={@can_manage?}
              id="btn-open-link-dependency"
              variant={:filled}
              size={:xs}
              phx-click="open_link_dependency"
            >
              <.icon name="hero-plus" class="w-3.5 h-3.5" /> Link App
            </.synergy_button>
          </div>

          <%= if @upstream_deps == [] do %>
            <p class="text-xs text-neutral-400 py-6 text-center border border-dashed border-neutral-200 dark:border-neutral-700">
              No internal upstream application dependencies linked.
            </p>
          <% else %>
            <div
              id="app-upstream-deps"
              class="divide-y divide-neutral-100 dark:divide-neutral-800 border border-neutral-100 dark:border-neutral-800"
            >
              <div
                :for={dep <- @upstream_deps}
                id={"upstream-dep-#{dep.id}"}
                class="p-3 flex items-center justify-between gap-3"
              >
                <div class="min-w-0">
                  <div class="flex items-center gap-2 flex-wrap">
                    <.link
                      navigate={~p"/ownership/applications/#{dep.target_application.id}"}
                      class="text-sm font-medium text-neutral-900 dark:text-neutral-100 hover:underline"
                    >
                      {dep.target_application.name}
                    </.link>
                    <.synergy_badge tone={:accent}>{dep.dependency_type}</.synergy_badge>
                  </div>
                  <p :if={dep.notes} class="text-2xs text-neutral-500 mt-0.5">{dep.notes}</p>
                </div>
                <.synergy_button
                  :if={@can_manage?}
                  id={"btn-unlink-dep-#{dep.id}"}
                  size={:xs}
                  phx-click="unlink_dependency"
                  phx-value-dependency_id={dep.id}
                >
                  Remove
                </.synergy_button>
              </div>
            </div>
          <% end %>
        </div>

        <div class="border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-900 p-5 space-y-4">
          <div>
            <h2 class="text-xs font-medium uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
              Used By (Downstream / Blast Radius)
            </h2>
            <p class="text-2xs text-neutral-400 mt-0.5">
              Applications that rely on {@app.name} as a datasource, backend, or embedded widget.
            </p>
          </div>

          <%= if @downstream_deps == [] do %>
            <p class="text-xs text-neutral-400 py-6 text-center border border-dashed border-neutral-200 dark:border-neutral-700">
              No downstream applications depend on {@app.name}.
            </p>
          <% else %>
            <div
              id="app-downstream-deps"
              class="divide-y divide-neutral-100 dark:divide-neutral-800 border border-neutral-100 dark:border-neutral-800"
            >
              <div
                :for={dep <- @downstream_deps}
                id={"downstream-dep-#{dep.id}"}
                class="p-3 flex items-center justify-between gap-3"
              >
                <div class="min-w-0">
                  <div class="flex items-center gap-2 flex-wrap">
                    <.link
                      navigate={~p"/ownership/applications/#{dep.source_application.id}"}
                      class="text-sm font-medium text-neutral-900 dark:text-neutral-100 hover:underline"
                    >
                      {dep.source_application.name}
                    </.link>
                    <.synergy_badge tone={:neutral}>{dep.dependency_type}</.synergy_badge>
                  </div>
                  <p :if={dep.notes} class="text-2xs text-neutral-500 mt-0.5">{dep.notes}</p>
                </div>
              </div>
            </div>
          <% end %>
        </div>
      </div>

      <%!-- 2. Third-Party & External SaaS Services --%>
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <div>
            <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
              Third-Party & External Services
            </h2>
            <p class="text-xs font-light text-neutral-400 mt-0.5">
              SaaS/PaaS integrations (e.g. Stripe, Gadget.dev, Algolia, Sendgrid, Shopify).
            </p>
          </div>
          <%= if @can_manage? do %>
            <button
              type="button"
              phx-click="open_link_service"
              id="btn-open-link-service"
              class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5"
            >
              <.icon name="hero-link" class="w-3.5 h-3.5" /> Link External Service
            </button>
          <% end %>
        </div>

        <%= if (@app.external_services || []) == [] do %>
          <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <.icon name="hero-cloud" class="w-10 h-10 text-neutral-300 mx-auto mb-3" />
            <h4 class="text-sm font-light text-neutral-500 mb-1">
              No external services linked
            </h4>
            <p class="text-xs font-light text-neutral-400 max-w-sm mx-auto mb-4">
              Record third-party SaaS platforms to track data processors and DORA/NIS2 supply chain compliance.
            </p>
            <%= if @can_manage? do %>
              <button
                type="button"
                phx-click="open_link_service"
                class="btn-line text-xs py-1.5 px-3"
              >
                Link First Service
              </button>
            <% end %>
          </div>
        <% else %>
          <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700">
            <%= for svc <- @app.external_services do %>
              <div class="p-4 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-700/50 transition-colors">
                <div>
                  <div class="flex items-center gap-2">
                    <h4 class="text-sm font-normal text-neutral-900 dark:text-neutral-100">
                      {svc.name}
                    </h4>
                    <span class="text-4xs uppercase font-mono px-1.5 py-0.2 rounded border bg-neutral-100 text-neutral-700 dark:bg-neutral-800 dark:text-neutral-300">
                      {svc.service_type || "saas"}
                    </span>
                  </div>
                  <%= if svc.vendor do %>
                    <p class="text-xs text-neutral-500 font-light mt-0.5">
                      Vendor: {svc.vendor}
                    </p>
                  <% end %>
                </div>
                <%= if @can_manage? do %>
                  <button
                    type="button"
                    phx-click="unlink_external_service"
                    phx-value-service_id={svc.id}
                    data-confirm={"Unlink service #{svc.name} from this application?"}
                    class="text-neutral-400 hover:text-red-600 p-1 transition-colors"
                    title="Unlink service"
                  >
                    <.icon name="hero-x-mark" class="w-4 h-4" />
                  </button>
                <% end %>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  @doc "Renders the Architecture Constraints tab."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def constraints_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex items-center justify-between">
        <div>
          <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
            Policy-as-Code & Regulatory Constraints
          </h2>
          <p class="text-xs font-light text-neutral-400 mt-0.5">
            European Accessibility Act (EAA), NIS2, DORA, and GDPR compliance assertions.
          </p>
        </div>
        <%= if @can_manage? do %>
          <button
            type="button"
            phx-click="open_add_constraint"
            id="btn-open-add-constraint"
            class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5 text-emerald-600 border-emerald-200 hover:bg-emerald-50 dark:border-emerald-800 dark:hover:bg-emerald-950/40"
          >
            <.icon name="hero-plus" class="w-3.5 h-3.5" /> Register Constraint
          </button>
        <% end %>
      </div>

      <%= if (@app.constraints || []) == [] do %>
        <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
          <.icon name="hero-shield-check" class="w-10 h-10 text-neutral-300 mx-auto mb-3" />
          <h4 class="text-sm font-light text-neutral-500 mb-1">
            No architecture constraints defined
          </h4>
          <p class="text-xs font-light text-neutral-400 max-w-sm mx-auto mb-4">
            Define regulatory constraints (EAA Accessibility, NIS2 Incident Resilience, DORA ICT Risk) to monitor audit compliance.
          </p>
          <%= if @can_manage? do %>
            <button
              type="button"
              phx-click="open_add_constraint"
              class="btn-line text-xs py-1.5 px-3"
            >
              Register Policy
            </button>
          <% end %>
        </div>
      <% else %>
        <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700">
          <%= for c <- @app.constraints do %>
            <div class="p-4 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-700/50 transition-colors">
              <div>
                <div class="flex items-center gap-2">
                  <h4 class="text-sm font-normal text-neutral-900 dark:text-neutral-100">
                    {c.name}
                  </h4>
                  <span class="text-4xs uppercase font-mono px-1.5 py-0.2 rounded border bg-neutral-100 text-neutral-700 dark:bg-neutral-800 dark:text-neutral-300">
                    {c.category}
                  </span>
                  <span class={[
                    "text-4xs uppercase font-mono px-1.5 py-0.2 rounded border",
                    case c.compliance_status do
                      "compliant" ->
                        "bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950 dark:text-emerald-300 dark:border-emerald-800"

                      "non_compliant" ->
                        "bg-red-50 text-red-700 border-red-200 dark:bg-red-950 dark:text-red-300 dark:border-red-800"

                      _ ->
                        "bg-amber-50 text-amber-700 border-amber-200 dark:bg-amber-950 dark:text-amber-300 dark:border-amber-800"
                    end
                  ]}>
                    {c.compliance_status || "pending"}
                  </span>
                </div>
                <p class="text-xs text-neutral-400 mt-1 font-mono">
                  Rule: {c.rule_type} • Level: {c.enforcement_level}
                </p>
              </div>
              <%= if @can_manage? do %>
                <button
                  type="button"
                  phx-click="delete_constraint"
                  phx-value-id={c.id}
                  data-confirm={"Delete constraint #{c.name}?"}
                  class="text-neutral-400 hover:text-red-600 p-1 transition-colors"
                  title="Delete constraint"
                >
                  <.icon name="hero-trash" class="w-4 h-4" />
                </button>
              <% end %>
            </div>
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end

  @doc "Renders the Architecture tab."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def architecture_tab(assigns) do
    ~H"""
    <div class="space-y-8">
      <%!-- Value Streams Section --%>
      <div class="space-y-4">
        <div class="flex items-center justify-between">
          <div>
            <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
              Linked Value Streams
            </h2>
            <p class="text-xs font-light text-neutral-400 mt-0.5">
              Business value streams this application participates in.
            </p>
          </div>
          <%= if @can_manage? do %>
            <button
              type="button"
              id="btn-open-link-value-stream"
              phx-click="open_link_value_stream"
              class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5"
            >
              <.icon name="hero-link" class="w-3.5 h-3.5" /> Link Value Stream
            </button>
          <% end %>
        </div>

        <%= if (@app.value_streams || []) == [] do %>
          <div class="py-8 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <.icon name="hero-arrow-path" class="w-8 h-8 text-neutral-300 mx-auto mb-2" />
            <p class="text-xs font-light text-neutral-400">
              No value streams linked to this application.
            </p>
          </div>
        <% else %>
          <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700">
            <%= for vs <- @app.value_streams do %>
              <div class="p-3 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-700/50 transition-colors">
                <div class="flex items-center gap-3">
                  <.icon name="hero-arrow-path" class="w-4 h-4 text-blue-500" />
                  <div>
                    <div class="text-sm font-medium text-neutral-900 dark:text-neutral-100">
                      {vs.name}
                    </div>
                    <div class="text-3xs text-neutral-400 font-mono">
                      {vs.stage} · {vs.criticality}
                    </div>
                  </div>
                </div>
                <%= if @can_manage? do %>
                  <button
                    type="button"
                    phx-click="unlink_value_stream"
                    phx-value-value_stream_id={vs.id}
                    data-confirm={"Unlink #{vs.name} from this application?"}
                    class="text-neutral-400 hover:text-red-600 p-1"
                    title="Unlink"
                  >
                    <.icon name="hero-x-mark" class="w-4 h-4" />
                  </button>
                <% end %>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>

      <%!-- Business Capabilities Section --%>
      <div class="space-y-4">
        <div class="flex items-center justify-between">
          <div>
            <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
              Linked Business Capabilities
            </h2>
            <p class="text-xs font-light text-neutral-400 mt-0.5">
              Business capabilities this application provides or supports.
            </p>
          </div>
          <%= if @can_manage? do %>
            <button
              type="button"
              id="btn-open-link-capability"
              phx-click="open_link_capability"
              class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5"
            >
              <.icon name="hero-link" class="w-3.5 h-3.5" /> Link Capability
            </button>
          <% end %>
        </div>

        <%= if (@app.capabilities || []) == [] do %>
          <div class="py-8 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <.icon name="hero-puzzle-piece" class="w-8 h-8 text-neutral-300 mx-auto mb-2" />
            <p class="text-xs font-light text-neutral-400">
              No business capabilities linked to this application.
            </p>
          </div>
        <% else %>
          <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-3">
            <%= for cap <- @app.capabilities do %>
              <div class="border border-neutral-200 bg-white p-3 dark:border-neutral-700 dark:bg-neutral-800 flex items-center justify-between">
                <div class="flex items-center gap-2">
                  <.icon name="hero-puzzle-piece" class="w-4 h-4 text-emerald-500" />
                  <div>
                    <div class="text-sm font-medium text-neutral-900 dark:text-neutral-100">
                      {cap.name}
                    </div>
                    <div class="text-3xs text-neutral-400 font-mono">
                      {cap.category || "core"}
                    </div>
                  </div>
                </div>
                <%= if @can_manage? do %>
                  <button
                    type="button"
                    phx-click="unlink_capability"
                    phx-value-capability_id={cap.id}
                    data-confirm={"Unlink #{cap.name} from this application?"}
                    class="text-neutral-400 hover:text-red-600 p-1"
                    title="Unlink"
                  >
                    <.icon name="hero-x-mark" class="w-4 h-4" />
                  </button>
                <% end %>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  @doc """
  Renders the Audit Trail tab.

  `versions` is a LiveView stream (`stream(socket, :versions, ...)`); the total
  count is passed separately because streams cannot be counted or tested for
  emptiness.
  """
  attr :versions, :any, required: true
  attr :versions_count, :integer, required: true

  def audit_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <div class="flex items-center justify-between border-b border-neutral-100 pb-3 dark:border-neutral-800">
        <div>
          <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200">
            AshPaperTrail Compliance History
          </h2>
          <p class="text-xs font-light text-neutral-400 mt-0.5">
            Immutable audit ledger recording every lifecycle transition and attribute change.
          </p>
        </div>
        <span class="text-xs font-mono text-neutral-400">
          {@versions_count} revisions
        </span>
      </div>

      <%= if @versions_count == 0 do %>
        <div class="py-12 text-center text-xs text-neutral-400 italic">
          No audit trail records yet.
        </div>
      <% else %>
        <div
          id="application-audit-versions"
          phx-update="stream"
          class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700"
        >
          <div
            :for={{dom_id, v} <- @versions}
            id={dom_id}
            class="p-4 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-700/50 transition-colors"
          >
            <div>
              <div class="flex items-center gap-2">
                <span class="text-4xs uppercase font-mono px-1.5 py-0.2 rounded bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900 font-bold">
                  {v.version_action_name || "action"}
                </span>
                <span class="text-xs font-medium text-neutral-900 dark:text-neutral-100">
                  Revision #{v.version_source_id}
                </span>
              </div>
              <div class="text-2xs text-neutral-500 font-light mt-1">
                Recorded at: {v.version_inserted_at}
              </div>
            </div>
            <div class="text-right text-2xs font-mono text-neutral-400">
              <div :if={changed_fields(v) != ""}>changed: {changed_fields(v)}</div>
              <div class="mt-1">actor: {VersionActor.label(v)}</div>
            </div>
          </div>
        </div>
      <% end %>
    </div>
    """
  end

  @doc "Renders the Source Code Repositories tab (M:N `application_repositories`, ADR 0012)."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def repositories_tab(assigns) do
    ~H"""
    <div class="space-y-4">
      <div class="flex items-center justify-between">
        <div>
          <h2 class="text-xs font-medium uppercase tracking-widest text-neutral-500">
            Linked Source Repositories
          </h2>
          <p class="text-2xs text-neutral-400 mt-1">
            All domains attached to this application inherit these repositories for SCA and secret scanning.
          </p>
        </div>
        <.synergy_button
          :if={@can_manage?}
          id="btn-link-app-repository"
          variant={:filled}
          size={:xs}
          phx-click="open_link_repository"
        >
          <.icon name="hero-plus" class="w-3.5 h-3.5" /> Link Repository
        </.synergy_button>
      </div>

      <%= if (@app.repositories || []) == [] do %>
        <div class="border border-dashed border-neutral-200 dark:border-neutral-700 p-10 text-center space-y-1">
          <%= if @app.code_custody in ["agency", "vendor"] do %>
            <p class="text-xs font-medium text-neutral-600 dark:text-neutral-300">
              Source code is maintained externally ({@app.code_custody})
            </p>
            <p class="text-2xs text-neutral-400">
              {if @app.custody_notes && @app.custody_notes != "",
                do: @app.custody_notes,
                else: "No internal Git repository is required for this workload."}
            </p>
          <% else %>
            <p class="text-xs text-neutral-400">
              No repositories linked to this application yet.
            </p>
          <% end %>
        </div>
      <% else %>
        <div
          id="app-repositories-list"
          class="border border-neutral-200 dark:border-neutral-700 divide-y divide-neutral-100 dark:divide-neutral-800 bg-white dark:bg-neutral-900"
        >
          <div
            :for={repo <- @app.repositories}
            id={"app-repo-#{repo.id}"}
            class="p-4 flex items-center justify-between gap-4"
          >
            <div class="min-w-0">
              <div class="flex items-center gap-2 flex-wrap">
                <span class="font-mono text-sm font-medium text-neutral-900 dark:text-neutral-100 truncate">
                  {repo.external_id || repo.url}
                </span>
                <.synergy_badge tone={:neutral}>{repo.provider || "other"}</.synergy_badge>
                <.synergy_badge tone={:neutral}>{repo.kind}</.synergy_badge>
                <.synergy_badge
                  :if={(repo.vulnerability_count || 0) > 0}
                  tone={:danger}
                >
                  {repo.vulnerability_count} CVEs
                </.synergy_badge>
                <.synergy_badge
                  :if={(repo.secrets_count || 0) > 0}
                  tone={:warning}
                >
                  {repo.secrets_count} secrets
                </.synergy_badge>
              </div>
              <a
                href={repo.url}
                target="_blank"
                rel="noopener noreferrer"
                class="text-2xs font-mono text-neutral-400 hover:underline mt-1 inline-block truncate max-w-lg"
              >
                {repo.url}
              </a>
              <%= if match?(%Ravner.Inventory.Person{}, repo.technical_owner) do %>
                <div class="mt-1 text-2xs text-neutral-500 flex items-center gap-1.5">
                  <.icon name="hero-wrench-screwdriver" class="w-3 h-3 text-neutral-400" />
                  <span>Maintainer:</span>
                  <.link
                    navigate={~p"/ownership/people/#{repo.technical_owner.id}"}
                    class="font-medium text-neutral-700 dark:text-neutral-200 hover:underline"
                  >
                    {repo.technical_owner.first_name} {repo.technical_owner.last_name}
                  </.link>
                </div>
              <% end %>
            </div>
            <.synergy_button
              :if={@can_manage?}
              id={"btn-unlink-app-repo-#{repo.id}"}
              size={:xs}
              phx-click="unlink_repository"
              phx-value-repository_id={repo.id}
            >
              Unlink
            </.synergy_button>
          </div>
        </div>
      <% end %>
    </div>
    """
  end

  # Attributes touched by the revision; the actor itself comes from
  # `Ravner.Governance.VersionActor.label/1`.
  defp changed_fields(%{changes: changes}) when is_map(changes) do
    changes
    |> Map.drop(["inserted_at", "updated_at"])
    |> Map.keys()
    |> Enum.sort()
    |> Enum.join(", ")
  end

  defp changed_fields(_version), do: ""
end
