defmodule RavnerWeb.Components.ApplicationModals do
  @moduledoc """
  Modal dialogs for `RavnerWeb.OwnershipLive.ApplicationShow`.

  Every modal is rendered through `<.synergy_modal>` (see
  `documentation/architecture/design-system.md`) and only while the matching
  LiveView flag is set. The LiveView owns the forms, the candidate lists and
  the open/close events; these components are pure renderers.
  """
  use RavnerWeb, :html

  @doc """
  Edits the application workload metadata (name, type, criticality,
  lifecycle, hosting environment, description and notes).
  """
  attr :editing_metadata?, :boolean, required: true
  attr :app_edit_form, :any, required: true
  attr :hosting_environments, :list, default: []

  def edit_metadata_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@editing_metadata?}
      id="modal-edit-app-metadata"
      show={true}
      title="Edit Application Workload"
      on_close="close_edit_metadata"
    >
      <.form
        for={@app_edit_form}
        id="form-edit-app"
        phx-change="validate_app_edit"
        phx-submit="save_app_edit"
        class="space-y-4"
      >
        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Application Name *
          </label>
          <.input
            field={@app_edit_form[:name]}
            type="text"
            required
            class="w-full text-sm font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Type
            </label>
            <.input
              field={@app_edit_form[:app_type]}
              type="select"
              options={[
                {"Website", "website"},
                {"Storefront", "storefront"},
                {"API / Backend", "api"},
                {"CMS", "cms"},
                {"CRM", "crm"},
                {"PIM", "pim"},
                {"ERP", "erp"},
                {"Integration Hub", "integration_hub"},
                {"Portal", "portal"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Criticality
            </label>
            <.input
              field={@app_edit_form[:criticality]}
              type="select"
              options={[
                {"Mission Critical", "mission_critical"},
                {"Tier 1", "tier_1"},
                {"Operational", "operational"},
                {"Internal", "internal"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Lifecycle State
            </label>
            <.input
              field={@app_edit_form[:lifecycle_state]}
              type="select"
              options={[
                {"Active", "active"},
                {"Deprecated", "deprecated"},
                {"Under Migration", "under_migration"},
                {"Decommissioned", "decommissioned"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Hosting Environment
            </label>
            <.input
              field={@app_edit_form[:hosting_environment_id]}
              type="select"
              prompt="None (Unassigned)"
              options={
                Enum.map(@hosting_environments, fn env ->
                  {"#{env.name} (#{env.provider})", env.id}
                end)
              }
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Code Custody
            </label>
            <.input
              field={@app_edit_form[:code_custody]}
              type="select"
              options={[
                {"Internal (In-House Git)", "internal"},
                {"External Agency (No Internal Repo)", "agency"},
                {"Vendor / SaaS", "vendor"},
                {"Unknown", "unknown"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Documentation Status
            </label>
            <.input
              field={@app_edit_form[:documentation_status]}
              type="select"
              options={[
                {"Documented", "documented"},
                {"Partial", "partial"},
                {"Undocumented", "undocumented"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Custody / Agency Notes
          </label>
          <.input
            field={@app_edit_form[:custody_notes]}
            type="text"
            placeholder="e.g. Maintained by Agency XYZ (no GitHub access)"
            class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Description
          </label>
          <.input
            field={@app_edit_form[:description]}
            type="textarea"
            rows={2}
            class="w-full text-sm font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Architecture / Compliance Notes
          </label>
          <.input
            field={@app_edit_form[:notes]}
            type="textarea"
            rows={2}
            class="w-full text-sm font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div class="flex items-center justify-end gap-3 pt-3 border-t border-neutral-100 dark:border-neutral-800">
          <.synergy_button
            variant={:ghost}
            phx-click="close_edit_metadata"
          >
            Cancel
          </.synergy_button>
          <.synergy_button
            type="submit"
            variant={:filled}
          >
            Save Changes
          </.synergy_button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc """
  Searches unassigned domains and attaches one to the application.
  """
  attr :adding_domain?, :boolean, required: true
  attr :app, :map, required: true
  attr :candidate_domains, :list, default: []
  attr :domain_search_query, :string, default: ""

  def attach_domain_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@adding_domain?}
      id="modal-attach-domain"
      show={true}
      title="Attach Domain Endpoint"
      on_close="close_add_domain"
    >
      <form phx-change="search_domain_candidates" class="relative">
        <.icon
          name="hero-magnifying-glass"
          class="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-neutral-400"
        />
        <input
          type="text"
          name="query"
          value={@domain_search_query}
          placeholder="Search domain name..."
          class="w-full pl-9 pr-3 py-2 text-xs border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800"
        />
      </form>

      <% candidate_list =
        filter_candidate_domains(@candidate_domains, @domain_search_query, @app.id) %>

      <div class="border border-neutral-100 dark:border-neutral-800 divide-y divide-neutral-100 dark:divide-neutral-800 max-h-60 overflow-y-auto">
        <%= if candidate_list == [] do %>
          <div class="p-6 text-center text-xs text-neutral-400">
            No matching candidate domains found.
          </div>
        <% else %>
          <%= for d <- candidate_list do %>
            <div class="p-3 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-800">
              <div>
                <div class="text-sm font-medium text-neutral-900 dark:text-neutral-100">
                  {d.name}
                </div>
                <div class="text-3xs text-neutral-400">
                  Currently assigned: {if d.application_id,
                    do: "App ##{d.application_id}",
                    else: "None"}
                </div>
              </div>
              <.synergy_button
                variant={:filled}
                size={:xs}
                phx-click="attach_domain"
                phx-value-domain_id={d.id}
              >
                Attach
              </.synergy_button>
            </div>
          <% end %>
        <% end %>
      </div>

      <:footer>
        <.synergy_button phx-click="close_add_domain">
          Done
        </.synergy_button>
      </:footer>
    </.synergy_modal>
    """
  end

  @doc """
  Registers a new intermediate infrastructure component (Load Balancer, WAF/CDN,
  Reverse Proxy, VPN Gateway, Message Broker, Bastion) for the application.
  """
  attr :adding_infrastructure_node?, :boolean, required: true
  attr :infrastructure_node_form, :any, required: true
  attr :hosting_environments, :list, default: []

  def add_infrastructure_node_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@adding_infrastructure_node?}
      id="modal-add-infrastructure-node"
      show={true}
      title="Add Infrastructure Node"
      on_close="close_add_infrastructure_node"
    >
      <.form
        for={@infrastructure_node_form}
        id="form-add-infrastructure-node"
        phx-submit="save_infrastructure_node"
        class="space-y-4"
      >
        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Node Name *
          </label>
          <.input
            field={@infrastructure_node_form[:name]}
            type="text"
            placeholder="e.g. Cloudflare WAF / AWS ALB Primary"
            required
            class="w-full text-sm font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Component Type
            </label>
            <.input
              field={@infrastructure_node_form[:node_type]}
              type="select"
              options={[
                {"Load Balancer", "load_balancer"},
                {"WAF / CDN", "waf_cdn"},
                {"Reverse Proxy", "reverse_proxy"},
                {"VPN Gateway", "vpn_gateway"},
                {"Message Broker", "message_broker"},
                {"Cache Cluster", "cache_cluster"},
                {"Bastion Host", "bastion"},
                {"Other", "other"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Traffic Role
            </label>
            <.input
              field={@infrastructure_node_form[:role]}
              type="select"
              options={[
                {"Ingress", "ingress"},
                {"Security / Edge", "security"},
                {"Internal", "internal"},
                {"Messaging / Queue", "messaging"},
                {"Egress", "egress"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Provider / Vendor
            </label>
            <.input
              field={@infrastructure_node_form[:provider]}
              type="text"
              placeholder="e.g. AWS, Cloudflare, WireGuard, Nginx"
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Endpoint / Hostname
            </label>
            <.input
              field={@infrastructure_node_form[:endpoint]}
              type="text"
              placeholder="e.g. alb-prod-eu.internal"
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Hosting Environment
          </label>
          <.input
            field={@infrastructure_node_form[:hosting_environment_id]}
            type="select"
            prompt="Inherit from Application / Global"
            options={
              Enum.map(@hosting_environments, fn env ->
                {"#{env.name} (#{env.provider})", env.id}
              end)
            }
            class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Notes
          </label>
          <.input
            field={@infrastructure_node_form[:notes]}
            type="textarea"
            rows="2"
            placeholder="Routing rules, VIPs, failover notes..."
            class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div class="flex justify-end gap-3 pt-4 border-t border-neutral-100 dark:border-neutral-800">
          <button
            type="button"
            phx-click="close_add_infrastructure_node"
            class="btn-line text-xs py-1.5 px-4"
          >
            Cancel
          </button>
          <button
            type="submit"
            id="btn-submit-infrastructure-node"
            class="btn-line text-xs py-1.5 px-4 bg-neutral-900 text-white border-neutral-900 hover:bg-neutral-800 dark:bg-white dark:text-neutral-900 dark:border-white"
          >
            Add Node
          </button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc """
  Provisions a new datastore owned by the application.
  """
  attr :adding_datastore?, :boolean, required: true
  attr :datastore_form, :any, required: true
  attr :hosting_environments, :list, default: []

  def add_datastore_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@adding_datastore?}
      id="modal-add-datastore"
      show={true}
      title="Provision Application Datastore"
      on_close="close_add_datastore"
    >
      <.form
        for={@datastore_form}
        id="form-add-datastore"
        phx-submit="save_datastore"
        class="space-y-4"
      >
        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Datastore Name *
          </label>
          <.input
            field={@datastore_form[:name]}
            type="text"
            placeholder="e.g. Core Commerce Database"
            required
            class="w-full text-sm font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Store Engine
            </label>
            <.input
              field={@datastore_form[:store_type]}
              type="select"
              options={[
                {"PostgreSQL", "postgresql"},
                {"Redis", "redis"},
                {"MySQL", "mysql"},
                {"S3 / Object Store", "s3"},
                {"MongoDB", "mongodb"},
                {"Elasticsearch", "elasticsearch"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Role
            </label>
            <.input
              field={@datastore_form[:role]}
              type="select"
              options={[
                {"Primary Database", "primary_database"},
                {"Read Replica", "read_replica"},
                {"Cache Node", "cache"},
                {"Search Index", "search_index"},
                {"Analytics Warehouse", "analytics_warehouse"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Hosting Node
          </label>
          <.input
            field={@datastore_form[:hosting_environment_id]}
            type="select"
            prompt="Inherit from Application / Cloud Provider"
            options={
              Enum.map(@hosting_environments, fn env ->
                {"#{env.name} (#{env.provider})", env.id}
              end)
            }
            class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Notes
          </label>
          <.input
            field={@datastore_form[:notes]}
            type="text"
            placeholder="Version, connection details or notes"
            class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div class="flex items-center justify-end gap-3 pt-3 border-t border-neutral-100 dark:border-neutral-800">
          <.synergy_button
            variant={:ghost}
            phx-click="close_add_datastore"
          >
            Cancel
          </.synergy_button>
          <.synergy_button
            type="submit"
            variant={:filled}
          >
            Provision
          </.synergy_button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc """
  Lists external (SaaS) services and links the chosen one to the application.
  """
  attr :linking_service?, :boolean, required: true
  attr :app, :map, required: true
  attr :all_services, :list, default: []

  def link_service_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@linking_service?}
      id="modal-link-service"
      show={true}
      title="Link SaaS / External Service"
      on_close="close_link_service"
    >
      <div class="border border-neutral-100 dark:border-neutral-800 divide-y divide-neutral-100 dark:divide-neutral-800 max-h-64 overflow-y-auto">
        <%= for svc <- @all_services do %>
          <% already_linked? =
            Enum.any?(@app.external_services || [], fn s -> s.id == svc.id end) %>
          <div class="p-3 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-800">
            <div>
              <div class="text-sm font-medium text-neutral-900 dark:text-neutral-100">
                {svc.name}
              </div>
              <div class="text-3xs text-neutral-400">
                {svc.vendor} • {svc.service_type}
              </div>
            </div>
            <%= if already_linked? do %>
              <.synergy_badge tone={:success}>Linked</.synergy_badge>
            <% else %>
              <.synergy_button
                variant={:filled}
                size={:xs}
                phx-click="link_external_service"
                phx-value-service_id={svc.id}
              >
                Link
              </.synergy_button>
            <% end %>
          </div>
        <% end %>
      </div>

      <:footer>
        <.synergy_button phx-click="close_link_service">
          Done
        </.synergy_button>
      </:footer>
    </.synergy_modal>
    """
  end

  @doc """
  Links an internal upstream Application dependency (ADR 0013).
  """
  attr :all_applications, :list, required: true
  attr :app, :map, required: true
  attr :linking_dependency?, :boolean, required: true

  def link_dependency_modal(assigns) do
    candidates = Enum.reject(assigns.all_applications, &(&1.id == assigns.app.id))
    assigns = assign(assigns, :candidates, candidates)

    ~H"""
    <.synergy_modal
      :if={@linking_dependency?}
      id="modal-link-dependency"
      show={true}
      title="Link Related Upstream Application"
      subtitle={"Select an internal application that #{@app.name} depends on."}
      on_close="close_link_dependency"
    >
      <%= if @candidates == [] do %>
        <p class="text-xs text-neutral-400 py-6 text-center">
          No other applications registered yet.
        </p>
      <% else %>
        <form id="form-link-dependency" phx-submit="link_dependency" class="space-y-4">
          <div>
            <label class="block text-3xs uppercase tracking-widest text-neutral-500 mb-1.5">
              Target Application
            </label>
            <select
              name="target_application_id"
              required
              class="input-line w-full text-xs"
            >
              <option :for={candidate <- @candidates} value={candidate.id}>
                {candidate.name} ({candidate.app_type})
              </option>
            </select>
          </div>

          <div>
            <label class="block text-3xs uppercase tracking-widest text-neutral-500 mb-1.5">
              Dependency Type
            </label>
            <select name="dependency_type" required class="input-line w-full text-xs">
              <option value="headless_backend">Headless Backend (e.g. Magento / CMS)</option>
              <option value="etl_datasource">ETL / Datasource (e.g. pim-plug)</option>
              <option value="api">Internal API</option>
              <option value="webcomponent">Embedded WebComponent / Widget</option>
              <option value="auth">Authentication / Identity</option>
              <option value="event_stream">Event Stream / Queue</option>
              <option value="other">Other</option>
            </select>
          </div>

          <div>
            <label class="block text-3xs uppercase tracking-widest text-neutral-500 mb-1.5">
              Notes (optional)
            </label>
            <input
              type="text"
              name="notes"
              placeholder="e.g. Syncs product catalog every 15m"
              class="input-line w-full text-xs"
            />
          </div>

          <div class="flex justify-end gap-2 pt-2">
            <.synergy_button type="button" phx-click="close_link_dependency">
              Cancel
            </.synergy_button>
            <.synergy_button type="submit" variant={:filled} id="btn-submit-link-dependency">
              Link Dependency
            </.synergy_button>
          </div>
        </form>
      <% end %>
    </.synergy_modal>
    """
  end

  @doc """
  Links an existing `ProjectRepository` to the Application via M:N `application_repositories`
  with live search, same-project prioritization, and role selection (`frontend`, `backend`, `infra`, etc.).
  """
  attr :all_repositories, :list, required: true
  attr :app, :map, required: true
  attr :linking_repository?, :boolean, required: true
  attr :repo_search_query, :string, default: ""
  attr :repo_link_role, :string, default: "primary"

  def link_repository_modal(assigns) do
    filtered_repos =
      filter_and_sort_repositories(
        assigns.all_repositories,
        assigns.repo_search_query,
        assigns.app.project_id
      )

    assigns = assign(assigns, :filtered_repos, filtered_repos)

    ~H"""
    <.synergy_modal
      :if={@linking_repository?}
      id="modal-link-repository"
      show={true}
      title="Link Source Code Repository"
      subtitle={"Attach code or Terraform/IaC repositories to #{@app.name}."}
      on_close="close_link_repository"
      size={:lg}
    >
      <div class="grid grid-cols-1 sm:grid-cols-3 gap-3 mb-4">
        <form phx-change="search_link_repositories" class="sm:col-span-2">
          <input
            type="text"
            name="q"
            value={@repo_search_query}
            phx-debounce="150"
            placeholder="Filter by repo name, URL, or project..."
            id="input-search-link-repositories"
            class="input-line w-full text-xs"
          />
        </form>
        <form phx-change="select_repo_link_role">
          <select
            name="role"
            id="select-repo-link-role"
            class="input-line w-full text-xs"
            aria-label="Repository role"
          >
            <option value="primary" selected={@repo_link_role == "primary"}>Role: Primary</option>
            <option value="frontend" selected={@repo_link_role == "frontend"}>Role: Frontend</option>
            <option value="backend" selected={@repo_link_role == "backend"}>Role: Backend</option>
            <option value="infra" selected={@repo_link_role == "infra"}>
              Role: Infra / Terraform
            </option>
            <option value="webcomponent" selected={@repo_link_role == "webcomponent"}>
              Role: WebComponent
            </option>
            <option value="library" selected={@repo_link_role == "library"}>Role: Library</option>
          </select>
        </form>
      </div>

      <%= if @filtered_repos == [] do %>
        <p class="text-xs text-neutral-400 py-6 text-center">
          No matching repositories found.
        </p>
      <% else %>
        <div class="border border-neutral-100 dark:border-neutral-800 divide-y divide-neutral-100 dark:divide-neutral-800 max-h-72 overflow-y-auto">
          <%= for repo <- @filtered_repos do %>
            <% already_linked? =
              Enum.any?(@app.repositories || [], fn r -> r.id == repo.id end) %>
            <% same_project? = @app.project_id && repo.project_id == @app.project_id %>
            <div class="p-3 flex items-center justify-between gap-3 hover:bg-neutral-50 dark:hover:bg-neutral-800">
              <div class="min-w-0">
                <div class="flex items-center gap-2 flex-wrap">
                  <span class="text-sm font-mono font-medium text-neutral-900 dark:text-neutral-100 truncate">
                    {repo.external_id || repo.url}
                  </span>
                  <.synergy_badge :if={same_project?} tone={:accent}>This project</.synergy_badge>
                </div>
                <div class="text-3xs text-neutral-400 mt-0.5">
                  {repo.provider || "other"} • {repo.kind}
                  <%= if repo.project do %>
                    • {repo.project.name}
                  <% end %>
                </div>
              </div>
              <%= if already_linked? do %>
                <.synergy_badge tone={:success}>Linked</.synergy_badge>
              <% else %>
                <.synergy_button
                  id={"btn-modal-link-repo-#{repo.id}"}
                  variant={:filled}
                  size={:xs}
                  phx-click="link_repository"
                  phx-value-repository_id={repo.id}
                  phx-value-role={@repo_link_role}
                >
                  Link
                </.synergy_button>
              <% end %>
            </div>
          <% end %>
        </div>
      <% end %>

      <:footer>
        <.synergy_button phx-click="close_link_repository">
          Done
        </.synergy_button>
      </:footer>
    </.synergy_modal>
    """
  end

  defp filter_and_sort_repositories(repos, query, app_project_id) do
    q = query |> to_string() |> String.trim() |> String.downcase()

    repos
    |> Enum.filter(fn repo ->
      q == "" or
        String.contains?(String.downcase(repo.external_id || ""), q) or
        String.contains?(String.downcase(repo.url || ""), q) or
        String.contains?(String.downcase((repo.project && repo.project.name) || ""), q)
    end)
    |> Enum.sort_by(fn repo ->
      same_project_rank = if app_project_id && repo.project_id == app_project_id, do: 0, else: 1
      {same_project_rank, String.downcase(repo.external_id || repo.url || "")}
    end)
  end

  @doc """
  Adds a Confluence / Runbook / Architecture documentation link to an Application (ADR 0013).
  """
  attr :adding_doc_link?, :boolean, required: true
  attr :app, :map, required: true

  def add_doc_link_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@adding_doc_link?}
      id="modal-add-doc-link"
      show={true}
      title="Add Documentation Link"
      subtitle={"Attach a Confluence page, runbook, or spec to #{@app.name}."}
      on_close="close_add_doc_link"
    >
      <form id="form-add-doc-link" phx-submit="save_doc_link" class="space-y-4">
        <div>
          <label class="block text-3xs uppercase tracking-widest text-neutral-500 mb-1.5">
            Title
          </label>
          <input
            type="text"
            name="title"
            required
            placeholder="e.g. Green Petfood Frontend — Confluence Architecture"
            class="input-line w-full text-xs"
          />
        </div>

        <div>
          <label class="block text-3xs uppercase tracking-widest text-neutral-500 mb-1.5">
            URL
          </label>
          <input
            type="url"
            name="url"
            required
            placeholder="https://company.atlassian.net/wiki/spaces/..."
            class="input-line w-full text-xs"
          />
        </div>

        <div>
          <label class="block text-3xs uppercase tracking-widest text-neutral-500 mb-1.5">
            Kind
          </label>
          <select name="kind" required class="input-line w-full text-xs">
            <option value="confluence">Confluence / Wiki</option>
            <option value="runbook">Runbook / Operations</option>
            <option value="architecture">Architecture / ADR</option>
            <option value="api_docs">API Docs / OpenAPI</option>
            <option value="design">Design / Figma</option>
            <option value="other">Other</option>
          </select>
        </div>

        <div class="flex justify-end gap-2 pt-2">
          <.synergy_button type="button" phx-click="close_add_doc_link">
            Cancel
          </.synergy_button>
          <.synergy_button type="submit" variant={:filled} id="btn-submit-doc-link">
            Add Link
          </.synergy_button>
        </div>
      </form>
    </.synergy_modal>
    """
  end

  @doc """
  Registers a regulatory / architecture policy constraint.
  """
  attr :adding_constraint?, :boolean, required: true
  attr :constraint_form, :any, required: true

  def add_constraint_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@adding_constraint?}
      id="modal-add-constraint"
      show={true}
      title="Register Architecture Policy Constraint"
      on_close="close_add_constraint"
    >
      <.form
        for={@constraint_form}
        id="form-add-constraint"
        phx-submit="save_constraint"
        class="space-y-4"
      >
        <div>
          <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
            Constraint / Requirement Name *
          </label>
          <.input
            field={@constraint_form[:name]}
            type="text"
            placeholder="e.g. EAA WCAG 2.1 AA Compliance Mandate"
            required
            class="w-full text-sm font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Category
            </label>
            <.input
              field={@constraint_form[:category]}
              type="select"
              options={[
                {"Accessibility (EAA)", "accessibility"},
                {"Security (NIS2)", "security"},
                {"ICT Risk (DORA)", "resilience"},
                {"Privacy (GDPR)", "privacy"},
                {"Architecture Standard", "architecture"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Rule Type
            </label>
            <.input
              field={@constraint_form[:rule_type]}
              type="select"
              options={[
                {"Regulatory Mandate", "mandatory_compliance"},
                {"Security Policy", "security_baseline"},
                {"Standard Pattern", "design_pattern"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Enforcement Level
            </label>
            <.input
              field={@constraint_form[:enforcement_level]}
              type="select"
              options={[
                {"Blocking / Mandatory", "blocking"},
                {"Audit Warning", "warning"},
                {"Advisory", "advisory"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
          <div>
            <label class="block text-xs uppercase font-mono text-neutral-500 mb-1">
              Compliance Status
            </label>
            <.input
              field={@constraint_form[:compliance_status]}
              type="select"
              options={[
                {"Compliant", "compliant"},
                {"Non-Compliant", "non_compliant"},
                {"Under Audit", "under_audit"},
                {"Exempted", "exempted"}
              ]}
              class="w-full text-xs font-normal px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-800 rounded-none"
            />
          </div>
        </div>

        <div class="flex items-center justify-end gap-3 pt-3 border-t border-neutral-100 dark:border-neutral-800">
          <.synergy_button
            variant={:ghost}
            phx-click="close_add_constraint"
          >
            Cancel
          </.synergy_button>
          <.synergy_button
            type="submit"
            variant={:filled}
          >
            Register Policy
          </.synergy_button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc """
  Lists value streams and links the chosen one to the application.
  """
  attr :linking_value_stream?, :boolean, required: true
  attr :app, :map, required: true
  attr :all_value_streams, :list, default: []

  def link_value_stream_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@linking_value_stream?}
      id="modal-link-value-stream"
      show={true}
      title="Link Value Stream"
      on_close="close_link_value_stream"
    >
      <div class="border border-neutral-100 dark:border-neutral-800 divide-y divide-neutral-100 dark:divide-neutral-800 max-h-64 overflow-y-auto">
        <%= for vs <- @all_value_streams do %>
          <% already_linked? =
            Enum.any?(@app.value_streams || [], fn v -> v.id == vs.id end) %>
          <div class="p-3 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-800">
            <div>
              <div class="text-sm font-medium text-neutral-900 dark:text-neutral-100">
                {vs.name}
              </div>
              <div class="text-3xs text-neutral-400">
                {vs.stage} · {vs.criticality}
              </div>
            </div>
            <%= if already_linked? do %>
              <.synergy_badge tone={:success}>Linked</.synergy_badge>
            <% else %>
              <.synergy_button
                variant={:filled}
                size={:xs}
                phx-click="link_value_stream"
                phx-value-value_stream_id={vs.id}
              >
                Link
              </.synergy_button>
            <% end %>
          </div>
        <% end %>
      </div>

      <:footer>
        <.synergy_button phx-click="close_link_value_stream">
          Done
        </.synergy_button>
      </:footer>
    </.synergy_modal>
    """
  end

  @doc """
  Lists business capabilities and links the chosen one to the application.
  """
  attr :linking_capability?, :boolean, required: true
  attr :app, :map, required: true
  attr :all_capabilities, :list, default: []

  def link_capability_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@linking_capability?}
      id="modal-link-capability"
      show={true}
      title="Link Business Capability"
      on_close="close_link_capability"
    >
      <div class="border border-neutral-100 dark:border-neutral-800 divide-y divide-neutral-100 dark:divide-neutral-800 max-h-64 overflow-y-auto">
        <%= for cap <- @all_capabilities do %>
          <% already_linked? =
            Enum.any?(@app.capabilities || [], fn c -> c.id == cap.id end) %>
          <div class="p-3 flex items-center justify-between hover:bg-neutral-50 dark:hover:bg-neutral-800">
            <div>
              <div class="text-sm font-medium text-neutral-900 dark:text-neutral-100">
                {cap.name}
              </div>
              <div class="text-3xs text-neutral-400">
                {cap.category || "core"}
              </div>
            </div>
            <%= if already_linked? do %>
              <.synergy_badge tone={:success}>Linked</.synergy_badge>
            <% else %>
              <.synergy_button
                variant={:filled}
                size={:xs}
                phx-click="link_capability"
                phx-value-capability_id={cap.id}
              >
                Link
              </.synergy_button>
            <% end %>
          </div>
        <% end %>
      </div>

      <:footer>
        <.synergy_button phx-click="close_link_capability">
          Done
        </.synergy_button>
      </:footer>
    </.synergy_modal>
    """
  end

  # Domains that can still be attached to `current_app_id`: skip the ones
  # already attached to it, filter by the search query and cap the list.
  defp filter_candidate_domains(domains, query, current_app_id) do
    q = String.downcase(String.trim(query || ""))

    domains
    |> Enum.reject(fn d -> d.application_id == current_app_id end)
    |> Enum.filter(fn d ->
      if q == "", do: true, else: String.contains?(String.downcase(d.name), q)
    end)
    |> Enum.take(8)
  end
end
