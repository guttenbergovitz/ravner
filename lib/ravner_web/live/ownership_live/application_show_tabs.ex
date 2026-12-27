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
      <RavnerWeb.DS.toolbar id="topology-toolbar">
        <:left>
          <RavnerWeb.DS.toolbar_group label="Layers">
            <RavnerWeb.DS.toggle
              :for={{layer_id, label} <- @layer_defs}
              id={"topology-layer-#{layer_id}"}
              size={:sm}
              active={layer_id in @topology_layers}
              phx-click="topology_toggle_layer"
              phx-value-layer={layer_id}
            >
              {label}
            </RavnerWeb.DS.toggle>
          </RavnerWeb.DS.toolbar_group>
        </:left>
        <:right>
          <RavnerWeb.DS.toolbar_group>
            <RavnerWeb.DS.toggle
              id="topology-dir-lr"
              size={:sm}
              active={@topology_direction == "LR"}
              phx-click="topology_set_direction"
              phx-value-direction="LR"
            >
              LR
            </RavnerWeb.DS.toggle>
            <RavnerWeb.DS.toggle
              id="topology-dir-tb"
              size={:sm}
              active={@topology_direction == "TB"}
              phx-click="topology_set_direction"
              phx-value-direction="TB"
            >
              TB
            </RavnerWeb.DS.toggle>
          </RavnerWeb.DS.toolbar_group>
          <RavnerWeb.DS.toolbar_group>
            <RavnerWeb.DS.button
              id="topology-zoom-out"
              size={:xs}
              phx-click="topology_zoom_out"
              title="Zoom out"
            >
              &minus;
            </RavnerWeb.DS.button>
            <RavnerWeb.DS.button
              id="topology-zoom-in"
              size={:xs}
              phx-click="topology_zoom_in"
              title="Zoom in"
            >
              +
            </RavnerWeb.DS.button>
            <RavnerWeb.DS.button id="topology-fit-btn" size={:xs} phx-click="topology_fit">
              Fit
            </RavnerWeb.DS.button>
          </RavnerWeb.DS.toolbar_group>
          <RavnerWeb.DS.toolbar_group label="Export">
            <RavnerWeb.DS.button id="topology-export-d2" size={:xs} phx-click="topology_export_d2">
              D2
            </RavnerWeb.DS.button>
            <RavnerWeb.DS.button
              id="topology-export-mermaid"
              size={:xs}
              phx-click="topology_export_mermaid"
            >
              Mermaid
            </RavnerWeb.DS.button>
            <RavnerWeb.DS.button id="topology-export-png" size={:xs} phx-click="topology_export_png">
              PNG
            </RavnerWeb.DS.button>
          </RavnerWeb.DS.toolbar_group>
        </:right>
      </RavnerWeb.DS.toolbar>

      <div class="grid grid-cols-1 gap-4 lg:grid-cols-4">
        <div class="min-w-0 space-y-3 lg:col-span-3">
          <RavnerWeb.DS.card class="overflow-hidden">
            <div
              id="topology-graph-canvas"
              phx-hook="TopologyGraph"
              phx-update="ignore"
              data-graph={Jason.encode!(@topology_graph)}
              data-layers={Jason.encode!(@topology_layers)}
              data-direction={@topology_direction}
              class="h-[560px] w-full"
            >
            </div>
          </RavnerWeb.DS.card>
          <div class="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 text-xs text-(--muted)">
            <span>
              {@topology_graph.stats.nodes_count} nodes · {@topology_graph.stats.edges_count} edges · click a node to highlight its blast radius
            </span>
            <div class="flex items-center gap-3">
              <span class="inline-flex items-center gap-1.5">
                <span class="h-2 w-2 rounded-full bg-(--danger)"></span> Critical / down
              </span>
              <span class="inline-flex items-center gap-1.5">
                <span class="h-2 w-2 rounded-full bg-(--warning)"></span> Warning / gap
              </span>
              <span class="inline-flex items-center gap-1.5">
                <span class="h-2 w-2 rounded-full bg-(--success)"></span> Healthy
              </span>
            </div>
          </div>
        </div>

        <div class="min-w-0 space-y-4">
          <RavnerWeb.DS.panel id="topology-node-inspector" title="Node inspector">
            <%= if @selected_node do %>
              <div class="space-y-3">
                <div class="flex items-center justify-between gap-2">
                  <RavnerWeb.DS.tag>{@selected_node.kind}</RavnerWeb.DS.tag>
                  <RavnerWeb.DS.status_badge tone={node_tone(@selected_node.status)}>
                    {@selected_node.status}
                  </RavnerWeb.DS.status_badge>
                </div>
                <h3 class="break-words text-base font-semibold text-(--text-strong)">
                  {@selected_node.label}
                </h3>
                <p class="text-xs text-(--muted)">{@selected_node.subtitle}</p>

                <RavnerWeb.DS.definition_list>
                  <:item :for={{k, v} <- node_meta_rows(@selected_node)} term={to_string(k)}>
                    {to_string(v)}
                  </:item>
                </RavnerWeb.DS.definition_list>

                <div :if={@selected_node.href} class="pt-1">
                  <RavnerWeb.DS.text_link navigate={@selected_node.href}>
                    Open resource →
                  </RavnerWeb.DS.text_link>
                </div>
              </div>
            <% else %>
              <p class="text-xs text-(--muted)">
                Click any node on the canvas to see its metadata, open its page and highlight its blast radius.
              </p>
            <% end %>
          </RavnerWeb.DS.panel>

          <RavnerWeb.DS.panel id="topology-readiness-panel" title="Readiness gaps">
            <p class="mb-3 text-xs text-(--muted)">{length(@topology_graph.readiness_gaps)} open</p>

            <%= if @topology_graph.readiness_gaps == [] do %>
              <p class="text-sm text-(--success)">
                No governance or operational readiness gaps detected.
              </p>
            <% else %>
              <ul class="space-y-2">
                <li
                  :for={gap <- @topology_graph.readiness_gaps}
                  id={"readiness-gap-#{gap.code}"}
                  class={[
                    "space-y-2 rounded-md border-l-2 p-3 text-xs text-(--text)",
                    gap.severity == "critical" && "border-(--danger) bg-(--danger-soft)",
                    gap.severity != "critical" && "border-(--warning) bg-(--warning-soft)"
                  ]}
                >
                  <p>{gap.message}</p>
                  <div :if={@can_manage?} class="flex flex-wrap items-center gap-2">
                    <RavnerWeb.DS.link_button
                      size={:xs}
                      navigate={
                        ~p"/admin/risk-exceptions?#{%{target_type: "application", target_id: @app.id, finding_ref: gap.code, title: gap.message}}"
                      }
                    >
                      Accept risk
                    </RavnerWeb.DS.link_button>
                    <%= if ticket = Map.get(@gap_tickets, gap.code) do %>
                      <RavnerWeb.DS.text_link
                        href={ticket.external_url}
                        target="_blank"
                        rel="noopener noreferrer"
                      >
                        {ticket.external_key} ↗
                      </RavnerWeb.DS.text_link>
                    <% else %>
                      <RavnerWeb.DS.button
                        :if={@active_ticket_provider}
                        size={:xs}
                        phx-click="create_gap_ticket"
                        phx-value-code={gap.code}
                        phx-value-message={gap.message}
                      >
                        Create {String.upcase(@active_ticket_provider)} ticket
                      </RavnerWeb.DS.button>
                    <% end %>
                  </div>
                </li>
              </ul>
            <% end %>
          </RavnerWeb.DS.panel>
        </div>
      </div>
    </div>
    """
  end

  defp node_meta_rows(node) do
    (node.meta || %{}) |> Enum.reject(fn {_k, v} -> is_nil(v) or v == "" end)
  end

  defp node_tone("critical"), do: :danger
  defp node_tone("warning"), do: :warning
  defp node_tone("healthy"), do: :success
  defp node_tone(_), do: :neutral

  @doc "Renders the application Overview tab (hosting, network, compliance notes, documentation links)."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, default: false
  attr :discovery_notes, :list, default: []

  def overview_tab(assigns) do
    ~H"""
    <div class="grid grid-cols-1 gap-6 md:grid-cols-2">
      <RavnerWeb.DS.panel
        :if={@discovery_notes != []}
        id="app-discovery-notes"
        title="What people told us"
        eyebrow="Discovery"
        class="md:col-span-2"
      >
        <RavnerWeb.DiscoveryComponents.discovery_notes notes={@discovery_notes} />
      </RavnerWeb.DS.panel>

      <RavnerWeb.DS.panel title="Infrastructure and hosting" eyebrow="Node">
        <%= if @app.hosting_environment do %>
          <RavnerWeb.DS.definition_list>
            <:item term="Provider">{@app.hosting_environment.provider}</:item>
            <:item term="Environment node">{@app.hosting_environment.name}</:item>
            <:item term="Region">{@app.hosting_environment.region || "Global / multi-region"}</:item>
            <:item term="Classification">
              <RavnerWeb.DS.tag>{@app.hosting_environment.environment_type}</RavnerWeb.DS.tag>
            </:item>
          </RavnerWeb.DS.definition_list>
        <% else %>
          <RavnerWeb.DS.empty_block compact>
            No hosting environment configured.
          </RavnerWeb.DS.empty_block>
        <% end %>
      </RavnerWeb.DS.panel>

      <RavnerWeb.DS.panel title="Network boundary and ingress" eyebrow="Perimeter">
        <%= if @app.network_access do %>
          <RavnerWeb.DS.definition_list>
            <:item term="Zone name">{@app.network_access.name}</:item>
            <:item term="Access level">
              <RavnerWeb.DS.tag>{@app.network_access.access_level}</RavnerWeb.DS.tag>
            </:item>
            <:item term="Exposure">{@app.network_access.exposure || "Public ingress"}</:item>
          </RavnerWeb.DS.definition_list>
        <% else %>
          <RavnerWeb.DS.empty_block compact>
            No dedicated network access boundary specified.
          </RavnerWeb.DS.empty_block>
        <% end %>
      </RavnerWeb.DS.panel>

      <RavnerWeb.DS.panel title="Architecture and compliance notes" class="md:col-span-2">
        <%= if @app.notes && @app.notes != "" do %>
          <p class="whitespace-pre-line text-sm leading-relaxed text-(--text)">{@app.notes}</p>
        <% else %>
          <RavnerWeb.DS.empty_block compact>
            No technical notes or regulatory constraints entered for this workload yet.
          </RavnerWeb.DS.empty_block>
        <% end %>
      </RavnerWeb.DS.panel>

      <RavnerWeb.DS.panel
        id="app-documentation-card"
        title="Documentation and reference links"
        class="md:col-span-2"
      >
        <div class="-mt-4 mb-4 flex flex-wrap items-center justify-between gap-3">
          <p class="text-xs text-(--muted)">
            Confluence spaces, deployment runbooks, architecture diagrams and API specs.
          </p>
          <RavnerWeb.DS.button
            :if={@can_manage?}
            size={:xs}
            id="btn-open-add-doc-link"
            phx-click="open_add_doc_link"
          >
            <.icon name="hero-plus" class="h-3.5 w-3.5" /> Add link
          </RavnerWeb.DS.button>
        </div>

        <p :if={@app.custody_notes && @app.custody_notes != ""} class="mb-4 text-xs text-(--muted)">
          Code custody: <span class="text-(--text)">{@app.code_custody} — {@app.custody_notes}</span>
        </p>

        <%= if (@app.documentation_links || []) == [] do %>
          <RavnerWeb.DS.empty_block compact>
            No documentation links attached yet.
          </RavnerWeb.DS.empty_block>
        <% else %>
          <RavnerWeb.DS.card
            id="app-documentation-links-list"
            class="divide-y divide-(--border) overflow-hidden"
          >
            <div
              :for={link <- @app.documentation_links}
              id={"doc-link-#{link.id}"}
              class="flex items-center justify-between gap-3 px-5 py-3"
            >
              <div class="min-w-0">
                <div class="flex flex-wrap items-center gap-2">
                  <RavnerWeb.DS.tag>{link.kind}</RavnerWeb.DS.tag>
                  <a
                    href={link.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="inline-flex items-center gap-1 text-sm font-semibold text-(--text-strong) hover:text-(--accent-hover)"
                  >
                    {link.title}
                    <.icon name="hero-arrow-top-right-on-square" class="h-3 w-3 text-(--muted)" />
                  </a>
                </div>
                <p class="mt-0.5 max-w-xl truncate font-mono text-xs text-(--muted)">{link.url}</p>
              </div>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                size={:xs}
                id={"btn-delete-doc-link-#{link.id}"}
                phx-click="delete_doc_link"
                phx-value-link_id={link.id}
              >
                Remove
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.card>
        <% end %>
      </RavnerWeb.DS.panel>
    </div>
    """
  end

  @doc "Renders the Domains tab (domains served by the application)."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def domains_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <RavnerWeb.DS.section_header title="Attached domain endpoints">
        <:actions>
          <RavnerWeb.DS.button
            :if={@can_manage?}
            size={:sm}
            phx-click="open_add_domain"
            id="btn-open-attach-domain"
          >
            <.icon name="hero-plus" class="h-3.5 w-3.5" /> Attach domain
          </RavnerWeb.DS.button>
        </:actions>
      </RavnerWeb.DS.section_header>
      <p class="-mt-4 text-xs text-(--muted)">
        Public web hostnames that route traffic directly to this application.
      </p>

      <%= if (@app.domains || []) == [] do %>
        <RavnerWeb.DS.empty_block>
          <.icon name="hero-globe-alt" class="mx-auto mb-3 h-10 w-10 text-(--muted)" />
          <p class="text-sm font-semibold text-(--text-strong)">No domains attached</p>
          <p class="mx-auto mt-1 max-w-sm text-xs text-(--muted)">
            Attach scanned domains to map them to this application.
          </p>
          <div :if={@can_manage?} class="mt-4">
            <RavnerWeb.DS.button size={:sm} phx-click="open_add_domain">
              Attach first domain
            </RavnerWeb.DS.button>
          </div>
        </RavnerWeb.DS.empty_block>
      <% else %>
        <RavnerWeb.DS.card class="divide-y divide-(--border) overflow-hidden">
          <RavnerWeb.DS.list_row
            :for={d <- @app.domains}
            navigate={~p"/domains/#{d.id}"}
            title={d.name}
          >
            <:meta>
              <RavnerWeb.DS.tag>{d.lifecycle_state || "active"}</RavnerWeb.DS.tag>
              <RavnerWeb.DS.status_badge :if={d.technical_status} tone={:success}>
                {d.technical_status}
              </RavnerWeb.DS.status_badge>
            </:meta>
            <:trailing>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                size={:xs}
                phx-click="detach_domain"
                phx-value-domain_id={d.id}
                data-confirm={"Detach #{d.name} from this application?"}
                title="Detach domain"
                aria-label={"Detach #{d.name}"}
              >
                <.icon name="hero-x-mark" class="h-4 w-4" />
              </RavnerWeb.DS.button>
            </:trailing>
          </RavnerWeb.DS.list_row>
        </RavnerWeb.DS.card>
      <% end %>
    </div>
    """
  end

  @doc "Renders the Datastores tab."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def datastores_tab(assigns) do
    ~H"""
    <div class="space-y-10">
      <div class="space-y-6">
        <RavnerWeb.DS.section_header title="Bound datastores and persistence">
          <:actions>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:sm}
              phx-click="open_add_datastore"
              id="btn-open-add-datastore"
            >
              <.icon name="hero-plus" class="h-3.5 w-3.5" /> Add datastore
            </RavnerWeb.DS.button>
          </:actions>
        </RavnerWeb.DS.section_header>
        <p class="-mt-4 text-xs text-(--muted)">
          Databases, caches, object storage and search indexes this workload uses.
        </p>

        <%= if (@app.datastores || []) == [] do %>
          <RavnerWeb.DS.empty_block>
            <.icon name="hero-circle-stack" class="mx-auto mb-3 h-10 w-10 text-(--muted)" />
            <p class="text-sm font-semibold text-(--text-strong)">No datastores provisioned</p>
            <p class="mx-auto mt-1 max-w-sm text-xs text-(--muted)">
              Bind PostgreSQL, Redis, S3 or MySQL nodes to document compliance and data lineage.
            </p>
            <div :if={@can_manage?} class="mt-4">
              <RavnerWeb.DS.button size={:sm} phx-click="open_add_datastore">
                Provision datastore
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% else %>
          <div class="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-3">
            <RavnerWeb.DS.resource_card
              :for={ds <- @app.datastores}
              title={ds.name}
              meta={"Role: #{ds.role}"}
            >
              <:badges>
                <RavnerWeb.DS.tag>{ds.store_type}</RavnerWeb.DS.tag>
              </:badges>
              <:actions>
                <RavnerWeb.DS.button
                  :if={@can_manage?}
                  size={:xs}
                  phx-click="delete_datastore"
                  phx-value-id={ds.id}
                  data-confirm={"Delete datastore #{ds.name}?"}
                  title="Remove datastore"
                  aria-label={"Remove #{ds.name}"}
                >
                  <.icon name="hero-trash" class="h-3.5 w-3.5" />
                </RavnerWeb.DS.button>
              </:actions>
              <p :if={ds.notes}>{ds.notes}</p>
              <:footer>
                <span>ID #{ds.id}</span>
                <span>{ds.slug}</span>
              </:footer>
            </RavnerWeb.DS.resource_card>
          </div>
        <% end %>
      </div>

      <div class="space-y-6 border-t border-(--border) pt-10">
        <RavnerWeb.DS.section_header title="Network and infrastructure nodes">
          <:actions>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:sm}
              phx-click="open_add_infrastructure_node"
              id="btn-open-add-infrastructure-node"
            >
              <.icon name="hero-plus" class="h-3.5 w-3.5" /> Add infrastructure node
            </RavnerWeb.DS.button>
          </:actions>
        </RavnerWeb.DS.section_header>
        <p class="-mt-4 text-xs text-(--muted)">
          Load balancers, WAF and CDN edges, reverse proxies, VPN gateways and brokers in the request path.
        </p>

        <%= if (@app.infrastructure_nodes || []) == [] do %>
          <RavnerWeb.DS.empty_block>
            <.icon name="hero-server-stack" class="mx-auto mb-2 h-8 w-8 text-(--muted)" />
            <p class="text-sm font-semibold text-(--text-strong)">No infrastructure nodes mapped</p>
            <p class="mx-auto mt-1 max-w-md text-xs text-(--muted)">
              Register load balancers, WAF/CDN, VPN gateways or message brokers so they appear in the topology map.
            </p>
          </RavnerWeb.DS.empty_block>
        <% else %>
          <div class="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-3">
            <RavnerWeb.DS.resource_card
              :for={node <- @app.infrastructure_nodes}
              id={"infra-node-#{node.id}"}
              title={node.name}
              meta={node.endpoint}
            >
              <:badges>
                <RavnerWeb.DS.tag tone="active">
                  {Ravner.Inventory.InfrastructureNode.node_type_label(node.node_type)}
                </RavnerWeb.DS.tag>
                <RavnerWeb.DS.tag>{node.role}</RavnerWeb.DS.tag>
              </:badges>
              <:actions>
                <RavnerWeb.DS.button
                  :if={@can_manage?}
                  size={:xs}
                  id={"btn-delete-infra-node-#{node.id}"}
                  phx-click="delete_infrastructure_node"
                  phx-value-id={node.id}
                  data-confirm={"Remove infrastructure node #{node.name}?"}
                  title="Remove infrastructure node"
                  aria-label={"Remove #{node.name}"}
                >
                  <.icon name="hero-trash" class="h-3.5 w-3.5" />
                </RavnerWeb.DS.button>
              </:actions>
              <p :if={node.provider}>Provider: {node.provider}</p>
              <p :if={node.notes} class="mt-2">{node.notes}</p>
              <:footer>
                <span>ID #{node.id}</span>
                <span>{node.slug}</span>
              </:footer>
            </RavnerWeb.DS.resource_card>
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
      <div class="grid grid-cols-1 gap-6 lg:grid-cols-2">
        <RavnerWeb.DS.panel title="Depends on (upstream)" eyebrow="Internal">
          <div class="-mt-3 mb-4 flex flex-wrap items-center justify-between gap-3">
            <p class="text-xs text-(--muted)">
              Internal backends, headless CMS and ETL pipelines this app calls.
            </p>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:xs}
              id="btn-open-link-dependency"
              phx-click="open_link_dependency"
            >
              <.icon name="hero-plus" class="h-3.5 w-3.5" /> Link app
            </RavnerWeb.DS.button>
          </div>

          <%= if @upstream_deps == [] do %>
            <RavnerWeb.DS.empty_block compact>
              No internal upstream dependencies linked.
            </RavnerWeb.DS.empty_block>
          <% else %>
            <div id="app-upstream-deps" class="divide-y divide-(--border) border-t border-(--border)">
              <div
                :for={dep <- @upstream_deps}
                id={"upstream-dep-#{dep.id}"}
                class="flex items-center justify-between gap-3 py-3"
              >
                <div class="min-w-0">
                  <div class="flex flex-wrap items-center gap-2">
                    <RavnerWeb.DS.text_link navigate={
                      ~p"/ownership/applications/#{dep.target_application.id}"
                    }>
                      {dep.target_application.name}
                    </RavnerWeb.DS.text_link>
                    <RavnerWeb.DS.tag tone="active">{dep.dependency_type}</RavnerWeb.DS.tag>
                  </div>
                  <p :if={dep.notes} class="mt-0.5 text-xs text-(--muted)">{dep.notes}</p>
                </div>
                <RavnerWeb.DS.button
                  :if={@can_manage?}
                  size={:xs}
                  id={"btn-unlink-dep-#{dep.id}"}
                  phx-click="unlink_dependency"
                  phx-value-dependency_id={dep.id}
                >
                  Remove
                </RavnerWeb.DS.button>
              </div>
            </div>
          <% end %>
        </RavnerWeb.DS.panel>

        <RavnerWeb.DS.panel title="Used by (downstream)" eyebrow="Blast radius">
          <p class="-mt-3 mb-4 text-xs text-(--muted)">
            Applications that rely on {@app.name} as a datasource, backend or embedded widget.
          </p>

          <%= if @downstream_deps == [] do %>
            <RavnerWeb.DS.empty_block compact>
              No downstream applications depend on {@app.name}.
            </RavnerWeb.DS.empty_block>
          <% else %>
            <div
              id="app-downstream-deps"
              class="divide-y divide-(--border) border-t border-(--border)"
            >
              <div
                :for={dep <- @downstream_deps}
                id={"downstream-dep-#{dep.id}"}
                class="flex items-center justify-between gap-3 py-3"
              >
                <div class="min-w-0">
                  <div class="flex flex-wrap items-center gap-2">
                    <RavnerWeb.DS.text_link navigate={
                      ~p"/ownership/applications/#{dep.source_application.id}"
                    }>
                      {dep.source_application.name}
                    </RavnerWeb.DS.text_link>
                    <RavnerWeb.DS.tag>{dep.dependency_type}</RavnerWeb.DS.tag>
                  </div>
                  <p :if={dep.notes} class="mt-0.5 text-xs text-(--muted)">{dep.notes}</p>
                </div>
              </div>
            </div>
          <% end %>
        </RavnerWeb.DS.panel>
      </div>

      <div class="space-y-6">
        <RavnerWeb.DS.section_header title="Third-party and external services">
          <:actions>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:sm}
              id="btn-open-link-service"
              phx-click="open_link_service"
            >
              <.icon name="hero-link" class="h-3.5 w-3.5" /> Link external service
            </RavnerWeb.DS.button>
          </:actions>
        </RavnerWeb.DS.section_header>
        <p class="-mt-4 text-xs text-(--muted)">
          SaaS and PaaS integrations (payments, search, email, commerce). Record them for supply-chain compliance.
        </p>

        <%= if (@app.external_services || []) == [] do %>
          <RavnerWeb.DS.empty_block>
            <.icon name="hero-cloud" class="mx-auto mb-3 h-10 w-10 text-(--muted)" />
            <p class="text-sm font-semibold text-(--text-strong)">No external services linked</p>
            <p class="mx-auto mt-1 max-w-sm text-xs text-(--muted)">
              Record third-party platforms to track data processors and supply-chain obligations.
            </p>
            <div :if={@can_manage?} class="mt-4">
              <RavnerWeb.DS.button size={:sm} phx-click="open_link_service">
                Link first service
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% else %>
          <RavnerWeb.DS.card class="divide-y divide-(--border) overflow-hidden">
            <div
              :for={svc <- @app.external_services}
              class="flex items-center justify-between gap-4 px-5 py-4"
            >
              <div class="min-w-0">
                <div class="flex flex-wrap items-center gap-2">
                  <h4 class="text-sm font-semibold text-(--text-strong)">{svc.name}</h4>
                  <RavnerWeb.DS.tag>{svc.service_type || "saas"}</RavnerWeb.DS.tag>
                </div>
                <p :if={svc.vendor} class="mt-0.5 text-xs text-(--muted)">Vendor: {svc.vendor}</p>
              </div>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                size={:xs}
                phx-click="unlink_external_service"
                phx-value-service_id={svc.id}
                data-confirm={"Unlink service #{svc.name} from this application?"}
                title="Unlink service"
                aria-label={"Unlink #{svc.name}"}
              >
                <.icon name="hero-x-mark" class="h-4 w-4" />
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.card>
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
      <RavnerWeb.DS.section_header title="Policy-as-code and regulatory constraints">
        <:actions>
          <RavnerWeb.DS.button
            :if={@can_manage?}
            size={:sm}
            id="btn-open-add-constraint"
            phx-click="open_add_constraint"
          >
            <.icon name="hero-plus" class="h-3.5 w-3.5" /> Register constraint
          </RavnerWeb.DS.button>
        </:actions>
      </RavnerWeb.DS.section_header>
      <p class="-mt-4 text-xs text-(--muted)">
        Accessibility (EAA), NIS2, DORA and GDPR compliance assertions for this application.
      </p>

      <%= if (@app.constraints || []) == [] do %>
        <RavnerWeb.DS.empty_block>
          <.icon name="hero-shield-check" class="mx-auto mb-3 h-10 w-10 text-(--muted)" />
          <p class="text-sm font-semibold text-(--text-strong)">
            No architecture constraints defined
          </p>
          <p class="mx-auto mt-1 max-w-sm text-xs text-(--muted)">
            Define constraints (EAA accessibility, NIS2 resilience, DORA ICT risk) to monitor audit compliance.
          </p>
          <div :if={@can_manage?} class="mt-4">
            <RavnerWeb.DS.button size={:sm} phx-click="open_add_constraint">
              Register policy
            </RavnerWeb.DS.button>
          </div>
        </RavnerWeb.DS.empty_block>
      <% else %>
        <RavnerWeb.DS.card class="divide-y divide-(--border) overflow-hidden">
          <div :for={c <- @app.constraints} class="flex items-center justify-between gap-4 px-5 py-4">
            <div class="min-w-0">
              <div class="flex flex-wrap items-center gap-2">
                <h4 class="text-sm font-semibold text-(--text-strong)">{c.name}</h4>
                <RavnerWeb.DS.tag>{c.category}</RavnerWeb.DS.tag>
                <RavnerWeb.DS.status_badge tone={constraint_tone(c.compliance_status)}>
                  {c.compliance_status || "pending"}
                </RavnerWeb.DS.status_badge>
              </div>
              <p class="mt-1 font-mono text-xs text-(--muted)">
                Rule: {c.rule_type} · Level: {c.enforcement_level}
              </p>
            </div>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:xs}
              phx-click="delete_constraint"
              phx-value-id={c.id}
              data-confirm={"Delete constraint #{c.name}?"}
              title="Delete constraint"
              aria-label={"Delete #{c.name}"}
            >
              <.icon name="hero-trash" class="h-4 w-4" />
            </RavnerWeb.DS.button>
          </div>
        </RavnerWeb.DS.card>
      <% end %>
    </div>
    """
  end

  defp constraint_tone("compliant"), do: :success
  defp constraint_tone("non_compliant"), do: :danger
  defp constraint_tone(_), do: :warning

  @doc "Renders the Architecture tab."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def architecture_tab(assigns) do
    ~H"""
    <div class="space-y-10">
      <div class="space-y-4">
        <RavnerWeb.DS.section_header title="Value streams">
          <:actions>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:sm}
              id="btn-open-link-value-stream"
              phx-click="open_link_value_stream"
            >
              <.icon name="hero-link" class="h-3.5 w-3.5" /> Link value stream
            </RavnerWeb.DS.button>
          </:actions>
        </RavnerWeb.DS.section_header>
        <p class="-mt-4 text-xs text-(--muted)">
          Business value streams this application takes part in.
        </p>

        <%= if (@app.value_streams || []) == [] do %>
          <RavnerWeb.DS.empty_block compact>
            No value streams linked to this application.
          </RavnerWeb.DS.empty_block>
        <% else %>
          <RavnerWeb.DS.card class="divide-y divide-(--border) overflow-hidden">
            <div
              :for={vs <- @app.value_streams}
              class="flex items-center justify-between gap-4 px-5 py-3"
            >
              <div class="min-w-0">
                <p class="text-sm font-semibold text-(--text-strong)">{vs.name}</p>
                <p class="font-mono text-xs text-(--muted)">{vs.stage} · {vs.criticality}</p>
              </div>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                size={:xs}
                phx-click="unlink_value_stream"
                phx-value-value_stream_id={vs.id}
                data-confirm={"Unlink #{vs.name} from this application?"}
                title="Unlink"
                aria-label={"Unlink #{vs.name}"}
              >
                <.icon name="hero-x-mark" class="h-4 w-4" />
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.card>
        <% end %>
      </div>

      <div class="space-y-4">
        <RavnerWeb.DS.section_header title="Business capabilities">
          <:actions>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:sm}
              id="btn-open-link-capability"
              phx-click="open_link_capability"
            >
              <.icon name="hero-link" class="h-3.5 w-3.5" /> Link capability
            </RavnerWeb.DS.button>
          </:actions>
        </RavnerWeb.DS.section_header>
        <p class="-mt-4 text-xs text-(--muted)">
          Business capabilities this application provides or supports.
        </p>

        <%= if (@app.capabilities || []) == [] do %>
          <RavnerWeb.DS.empty_block compact>
            No business capabilities linked to this application.
          </RavnerWeb.DS.empty_block>
        <% else %>
          <div class="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-3">
            <RavnerWeb.DS.card
              :for={cap <- @app.capabilities}
              class="flex items-center justify-between gap-3 p-4"
            >
              <div class="min-w-0">
                <p class="truncate text-sm font-semibold text-(--text-strong)">{cap.name}</p>
                <p class="font-mono text-xs text-(--muted)">{cap.category || "core"}</p>
              </div>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                size={:xs}
                phx-click="unlink_capability"
                phx-value-capability_id={cap.id}
                data-confirm={"Unlink #{cap.name} from this application?"}
                title="Unlink"
                aria-label={"Unlink #{cap.name}"}
              >
                <.icon name="hero-x-mark" class="h-4 w-4" />
              </RavnerWeb.DS.button>
            </RavnerWeb.DS.card>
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
      <RavnerWeb.DS.section_header title="Compliance history">
        <:actions>
          <RavnerWeb.DS.tag>{@versions_count} revisions</RavnerWeb.DS.tag>
        </:actions>
      </RavnerWeb.DS.section_header>
      <p class="-mt-4 text-xs text-(--muted)">
        Immutable audit ledger of every lifecycle transition and attribute change.
      </p>

      <%= if @versions_count == 0 do %>
        <RavnerWeb.DS.empty_block compact>No audit trail records yet.</RavnerWeb.DS.empty_block>
      <% else %>
        <RavnerWeb.DS.card
          id="application-audit-versions"
          phx-update="stream"
          class="divide-y divide-(--border) overflow-hidden"
        >
          <div
            :for={{dom_id, v} <- @versions}
            id={dom_id}
            class="flex items-center justify-between gap-4 px-5 py-4"
          >
            <div class="min-w-0">
              <div class="flex flex-wrap items-center gap-2">
                <RavnerWeb.DS.tag tone="active">{v.version_action_name || "action"}</RavnerWeb.DS.tag>
                <span class="text-sm font-semibold text-(--text-strong)">
                  Revision #{v.version_source_id}
                </span>
              </div>
              <p class="mt-1 text-xs text-(--muted)">Recorded at {v.version_inserted_at}</p>
            </div>
            <div class="shrink-0 text-right font-mono text-xs text-(--muted)">
              <p :if={changed_fields(v) != ""}>changed: {changed_fields(v)}</p>
              <p class="mt-1">actor: {VersionActor.label(v)}</p>
            </div>
          </div>
        </RavnerWeb.DS.card>
      <% end %>
    </div>
    """
  end

  @doc "Renders the Source Code Repositories tab (M:N `application_repositories`, ADR 0012)."
  attr :app, :map, required: true
  attr :can_manage?, :boolean, required: true

  def repositories_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <RavnerWeb.DS.section_header title="Linked source repositories">
        <:actions>
          <RavnerWeb.DS.button
            :if={@can_manage?}
            size={:sm}
            id="btn-link-app-repository"
            phx-click="open_link_repository"
          >
            <.icon name="hero-plus" class="h-3.5 w-3.5" /> Link repository
          </RavnerWeb.DS.button>
        </:actions>
      </RavnerWeb.DS.section_header>
      <p class="-mt-4 text-xs text-(--muted)">
        All domains attached to this application inherit these repositories for SCA and secret scanning.
      </p>

      <%= if (@app.repositories || []) == [] do %>
        <RavnerWeb.DS.empty_block>
          <%= if @app.code_custody in ["agency", "vendor"] do %>
            <p class="text-sm font-semibold text-(--text-strong)">
              Source code is maintained externally ({@app.code_custody})
            </p>
            <p class="mt-1 text-xs text-(--muted)">
              {if @app.custody_notes && @app.custody_notes != "",
                do: @app.custody_notes,
                else: "No internal Git repository is required for this workload."}
            </p>
          <% else %>
            <p class="text-xs text-(--muted)">No repositories linked to this application yet.</p>
          <% end %>
        </RavnerWeb.DS.empty_block>
      <% else %>
        <RavnerWeb.DS.card
          id="app-repositories-list"
          class="divide-y divide-(--border) overflow-hidden"
        >
          <div
            :for={repo <- @app.repositories}
            id={"app-repo-#{repo.id}"}
            class="flex items-center justify-between gap-4 px-5 py-4"
          >
            <div class="min-w-0">
              <div class="flex flex-wrap items-center gap-2">
                <span class="truncate font-mono text-sm font-semibold text-(--text-strong)">
                  {repo.external_id || repo.url}
                </span>
                <RavnerWeb.DS.tag>{repo.provider || "other"}</RavnerWeb.DS.tag>
                <RavnerWeb.DS.tag>{repo.kind}</RavnerWeb.DS.tag>
                <RavnerWeb.DS.status_badge :if={(repo.vulnerability_count || 0) > 0} tone={:danger}>
                  {repo.vulnerability_count} CVEs
                </RavnerWeb.DS.status_badge>
                <RavnerWeb.DS.status_badge :if={(repo.secrets_count || 0) > 0} tone={:warning}>
                  {repo.secrets_count} secrets
                </RavnerWeb.DS.status_badge>
              </div>
              <a
                href={repo.url}
                target="_blank"
                rel="noopener noreferrer"
                class="mt-1 inline-block max-w-lg truncate font-mono text-xs text-(--muted) hover:text-(--text)"
              >
                {repo.url}
              </a>
              <p
                :if={match?(%Ravner.Inventory.Person{}, repo.technical_owner)}
                class="mt-1 text-xs text-(--muted)"
              >
                Maintainer:
                <RavnerWeb.DS.text_link navigate={~p"/ownership/people/#{repo.technical_owner.id}"}>
                  {repo.technical_owner.first_name} {repo.technical_owner.last_name}
                </RavnerWeb.DS.text_link>
              </p>
            </div>
            <RavnerWeb.DS.button
              :if={@can_manage?}
              size={:xs}
              id={"btn-unlink-app-repo-#{repo.id}"}
              phx-click="unlink_repository"
              phx-value-repository_id={repo.id}
            >
              Unlink
            </RavnerWeb.DS.button>
          </div>
        </RavnerWeb.DS.card>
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
