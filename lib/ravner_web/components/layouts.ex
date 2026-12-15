defmodule RavnerWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use RavnerWeb, :html

  embed_templates("layouts/*")

  @doc """
  Renders your app layout with the top navigation bar, flash group, and main content.
  """
  attr(:flash, :map, required: true, doc: "the map of flash messages")

  attr(:current_scope, :map,
    default: nil,
    doc: "the current scope"
  )

  attr(:current_path, :string,
    default: "/",
    doc: "the current request path for active navigation highlighting"
  )

  slot(:inner_block, required: true)

  def app(assigns) do
    assigns = assign(assigns, :resolved_path, assigns.current_path || "/")

    ~H"""
    <%= if @current_scope && @current_scope.user do %>
      <.app_header current_scope={@current_scope} current_path={@resolved_path} />
    <% else %>
      <.anonymous_header current_scope={@current_scope} current_path={@resolved_path} />
    <% end %>
    <main class="flex-1 pb-8">
      <.flash_group flash={@flash} />
      {render_slot(@inner_block)}
    </main>
    """
  end

  attr(:current_scope, :map, required: true)
  attr(:current_path, :string, required: true)

  defp app_header(assigns) do
    groups = nav_groups(assigns.current_scope)

    assigns =
      assigns
      |> assign(:groups, groups)
      |> assign(:active_path, active_nav_path(groups, assigns.current_path))

    ~H"""
    <header
      id="app-header"
      class="dark sticky top-0 z-40 bg-(--bg) text-(--text) border-b border-(--border)"
    >
      <div class="page-container flex items-center justify-between gap-8 h-16">
        <div class="flex items-center gap-10 min-w-0">
          <RavnerWeb.DS.wordmark navigate={~p"/"} class="shrink-0" />

          <nav
            id="app-nav"
            phx-hook=".TopNav"
            aria-label="Main navigation"
            class="hidden xl:flex items-center gap-0.5"
          >
            <%= for group <- @groups do %>
              <.nav_group group={group} active_path={@active_path} ids?={true} />
            <% end %>
          </nav>
        </div>

        <div class="flex items-center gap-1 shrink-0">
          <.account_controls current_scope={@current_scope} ids?={true} />
        </div>
      </div>

      <details id="app-header-mobile" class="xl:hidden border-t border-(--border)">
        <summary class="flex items-center justify-between px-6 py-3 cursor-pointer list-none text-sm text-(--muted)">
          Menu <RavnerWeb.CoreComponents.icon name="hero-bars-3" class="size-4" />
        </summary>
        <nav
          id="app-nav-mobile"
          aria-label="Main navigation (mobile)"
          class="px-4 pb-4 space-y-4"
        >
          <%= for group <- @groups do %>
            <div>
              <p class="eyebrow px-3 mb-1 text-(--accent-hover)">{group.title}</p>
              <%= for item <- group.items do %>
                <RavnerWeb.DS.nav_item
                  navigate={if !item[:external], do: item.path}
                  href={if item[:external], do: item.path}
                  icon={item.icon}
                  active={item.path == @active_path}
                >
                  {item.label}
                </RavnerWeb.DS.nav_item>
              <% end %>
            </div>
          <% end %>
          <.account_controls current_scope={@current_scope} ids?={false} />
        </nav>
      </details>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".TopNav">
        export default {
          mounted() {
            const closeAll = (except) =>
              this.el.querySelectorAll("details[open]").forEach((d) => {
                if (d !== except) d.open = false;
              });
            this.onToggle = (e) => {
              if (e.target.tagName === "DETAILS" && e.target.open) closeAll(e.target);
            };
            this.onDocClick = (e) => {
              this.el.querySelectorAll("details[open]").forEach((d) => {
                if (!d.contains(e.target)) d.open = false;
              });
            };
            this.onKey = (e) => {
              if (e.key === "Escape") closeAll(null);
            };
            this.el.addEventListener("toggle", this.onToggle, true);
            document.addEventListener("click", this.onDocClick);
            document.addEventListener("keydown", this.onKey);
          },
          destroyed() {
            this.el.removeEventListener("toggle", this.onToggle, true);
            document.removeEventListener("click", this.onDocClick);
            document.removeEventListener("keydown", this.onKey);
          }
        }
      </script>
    </header>
    """
  end

  attr(:group, :map, required: true)
  attr(:active_path, :string, default: nil)
  attr(:ids?, :boolean, default: true)

  defp nav_group(%{group: %{items: [item]}} = assigns) do
    assigns = assign(assigns, :item, item)

    ~H"""
    <RavnerWeb.DS.top_nav_link
      id={if @ids?, do: @item.id}
      navigate={if !@item[:external], do: @item.path}
      href={if @item[:external], do: @item.path}
      active={@item.path == @active_path}
    >
      {@item.label}
    </RavnerWeb.DS.top_nav_link>
    """
  end

  defp nav_group(assigns) do
    assigns =
      assign(assigns, :active?, Enum.any?(assigns.group.items, &(&1.path == assigns.active_path)))

    ~H"""
    <details class="relative group">
      <summary class={[
        "flex items-center gap-1 px-3 py-2 rounded-md text-sm cursor-pointer list-none select-none transition-colors [&::-webkit-details-marker]:hidden",
        @active? && "text-(--text-strong) font-normal",
        !@active? && "text-(--muted) hover:text-(--text-strong) hover:bg-(--surface-muted)"
      ]}>
        {@group.title}
        <RavnerWeb.CoreComponents.icon
          name="hero-chevron-down"
          class="size-3 transition-transform group-open:rotate-180"
        />
      </summary>
      <div class="absolute left-0 top-full z-50 mt-2 w-60 card-line p-2 space-y-0.5">
        <%= for item <- @group.items do %>
          <RavnerWeb.DS.nav_item
            id={if @ids?, do: item.id}
            navigate={if !item[:external], do: item.path}
            href={if item[:external], do: item.path}
            icon={item.icon}
            active={item.path == @active_path}
          >
            {item.label}
          </RavnerWeb.DS.nav_item>
        <% end %>
      </div>
    </details>
    """
  end

  attr(:current_scope, :map, required: true)
  attr(:ids?, :boolean, default: true)

  defp account_controls(assigns) do
    ~H"""
    <button
      id={if @ids?, do: "theme-toggle", else: "theme-toggle-mobile"}
      phx-hook=".ThemeToggle"
      type="button"
      class="inline-flex items-center justify-center size-9 rounded-md text-(--muted) hover:bg-(--surface-muted) hover:text-(--text-strong) transition-colors"
      title="Toggle theme"
      aria-label="Toggle dark mode"
    >
      <.icon name="hero-moon" class="size-4 block dark:hidden" />
      <.icon name="hero-sun" class="size-4 hidden dark:block" />
    </button>
    <details class="relative group">
      <summary class="inline-flex items-center gap-2 rounded-md px-2.5 py-1.5 text-sm text-(--muted) hover:bg-(--surface-muted) hover:text-(--text-strong) cursor-pointer list-none select-none transition-colors [&::-webkit-details-marker]:hidden">
        <.icon name="hero-user-circle" class="size-5" />
        <span class="hidden 2xl:inline truncate max-w-40">{@current_scope.user.email}</span>
      </summary>
      <div class="absolute right-0 top-full z-50 mt-2 w-60 card-line p-2 space-y-0.5">
        <p class="px-3 pt-1 pb-2 text-xs text-(--muted) truncate">{@current_scope.user.email}</p>
        <.link
          href={~p"/users/settings"}
          class="flex items-center gap-2.5 rounded-md px-3 py-1.5 text-sm text-(--text) hover:bg-(--surface-muted) transition-colors"
        >
          <.icon name="hero-cog-6-tooth" class="size-4 text-(--muted)" /> Account settings
        </.link>
        <.link
          href={~p"/users/log-out"}
          method="delete"
          class="flex items-center gap-2.5 rounded-md px-3 py-1.5 text-sm text-(--danger) hover:bg-(--danger-soft) transition-colors"
        >
          <.icon name="hero-arrow-right-on-rectangle" class="size-4" /> Log out
        </.link>
      </div>
    </details>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ThemeToggle">
      export default {
        mounted() {
          this.onClick = () => {
            const html = document.documentElement;
            const isDark = html.classList.toggle("dark");
            localStorage.setItem("theme", isDark ? "dark" : "light");
          };
          this.el.addEventListener("click", this.onClick);
        },
        destroyed() {
          if (this.onClick) this.el.removeEventListener("click", this.onClick);
        }
      }
    </script>
    """
  end

  # Navigation model. Role gates mirror the old dropdowns.
  defp nav_groups(scope) do
    role = scope.user.role
    editor? = role in [:admin, :editor]
    admin? = role == :admin

    [
      %{
        title: "Overview",
        icon: "hero-home",
        items: [
          item("nav-dashboard", "Dashboard", "/dashboard", "hero-squares-2x2")
        ]
      },
      %{
        title: "Inventory",
        icon: "hero-server-stack",
        items:
          [
            item("nav-domains", "Domains", "/domains", "hero-globe-alt"),
            item(
              "nav-applications",
              "Applications",
              "/ownership/landscape",
              "hero-cube-transparent"
            )
          ] ++
            if(editor?,
              do: [
                item(
                  "nav-repositories",
                  "Repositories",
                  "/admin/repositories",
                  "hero-code-bracket"
                ),
                item("nav-triage", "Asset triage", "/admin/triage", "hero-funnel")
              ],
              else: []
            )
      },
      %{
        title: "Ownership",
        icon: "hero-user-group",
        items: [
          item("nav-ownership", "Brands & organizations", "/ownership", "hero-building-office"),
          item("nav-delivery", "Delivery", "/ownership/delivery", "hero-truck")
        ]
      },
      %{
        title: "Governance",
        icon: "hero-scale",
        items:
          if(editor?,
            do: [
              item(
                "nav-governance-compliance",
                "Compliance",
                "/admin/compliance",
                "hero-shield-check"
              ),
              item(
                "nav-governance-risk-exceptions",
                "Risk exceptions",
                "/admin/risk-exceptions",
                "hero-exclamation-triangle"
              ),
              item(
                "nav-governance-renewals",
                "Renewals",
                "/admin/renewals",
                "hero-calendar-days"
              ),
              item(
                "nav-governance-executive",
                "Executive report",
                "/admin/reports/executive",
                "hero-document-chart-bar"
              )
            ],
            else: []
          )
      },
      %{
        title: "Operations",
        icon: "hero-wrench-screwdriver",
        items:
          [item("nav-uptime", "Uptime", "/uptime", "hero-signal")] ++
            if(admin?,
              do: [
                item(
                  "nav-certificates",
                  "Certificates",
                  "/admin/certificates",
                  "hero-lock-closed"
                ),
                item("nav-jobs", "Jobs", "/admin/jobs", "hero-cog-6-tooth"),
                item(
                  "nav-breach-findings",
                  "Breach findings",
                  "/admin/breach-findings",
                  "hero-bug-ant"
                )
              ],
              else: []
            )
      },
      %{
        title: "Admin",
        icon: "hero-cog-8-tooth",
        items:
          if(admin?,
            do: [
              item("nav-users", "Users & logins", "/admin/users", "hero-users"),
              item("nav-people", "People", "/admin/people", "hero-identification"),
              item("nav-invites", "Invites", "/admin/invites", "hero-envelope-open"),
              item("nav-api-tokens", "API tokens", "/admin/api-tokens", "hero-key"),
              item("nav-settings", "Settings", "/admin/settings", "hero-adjustments-horizontal"),
              item(
                "nav-delivery-settings",
                "Delivery",
                "/admin/settings/delivery",
                "hero-paper-airplane"
              ),
              item(
                "nav-notifications",
                "Notifications",
                "/admin/settings/notifications",
                "hero-bell"
              ),
              item("nav-design-system", "Design system", "/admin/design-system", "hero-swatch"),
              Map.put(
                item("nav-api-docs", "API docs", "/api/swagger-ui", "hero-document-text"),
                :external,
                true
              )
            ],
            else: []
          )
      }
    ]
    |> Enum.reject(fn group -> group.items == [] end)
  end

  defp item(id, label, path, icon), do: %{id: id, label: label, path: path, icon: icon}

  # Only the most specific matching item is active, so /ownership/delivery
  # does not also light up /ownership.
  defp active_nav_path(groups, current_path) do
    groups
    |> Enum.flat_map(& &1.items)
    |> Enum.map(& &1.path)
    |> Enum.filter(fn path ->
      current_path == path or String.starts_with?(current_path, path <> "/")
    end)
    |> Enum.max_by(&String.length/1, fn -> nil end)
  end

  attr(:current_scope, :map, default: nil)
  attr(:current_path, :string, required: true)

  defp anonymous_header(assigns) do
    ~H"""
    <header id="app-header" class="border-b border-(--border) bg-(--bg)">
      <nav
        aria-label="Main navigation"
        class="page-container py-4 flex items-center justify-between"
      >
        <RavnerWeb.DS.wordmark navigate={~p"/"} />
        <div class="flex items-center gap-3">
          <.link href={~p"/users/log-in"} class="btn-line btn-sm">Log in</.link>
        </div>
      </nav>
    </header>
    """
  end

  @doc """
  Unified Admin Shell wrapping `/admin/*` configuration and directory pages
  with a structured 4-section left sidebar (ADR 0017).
  """
  attr(:flash, :map, required: true)
  attr(:current_scope, :map, default: nil)
  attr(:current_path, :string, default: nil)
  slot(:inner_block, required: true)

  def admin_shell(assigns) do
    path = assigns[:current_path] || ""
    is_admin? = assigns[:current_scope] && assigns.current_scope.user.role == :admin

    assigns =
      assigns
      |> assign(:resolved_path, path)
      |> assign(:is_admin?, is_admin?)

    ~H"""
    <Layouts.section_shell
      flash={@flash}
      current_scope={@current_scope}
      current_path={@current_path}
      label="Admin sections"
      sidebar_id="admin-sidebar"
    >
      <:sidebar>
        <RavnerWeb.DS.side_nav_group title="People & Access">
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/users"}
            icon="hero-users"
            label="Users & Logins"
            active={String.starts_with?(@resolved_path, "/admin/users")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/people"}
            icon="hero-identification"
            label="People Directory"
            active={String.starts_with?(@resolved_path, "/admin/people")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/invites"}
            icon="hero-envelope-open"
            label="Invites"
            active={String.starts_with?(@resolved_path, "/admin/invites")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/api-tokens"}
            icon="hero-key"
            label="API Tokens"
            active={String.starts_with?(@resolved_path, "/admin/api-tokens")}
          />
        </RavnerWeb.DS.side_nav_group>
        <RavnerWeb.DS.side_nav_group title="Notifications & Delivery">
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/settings/delivery"}
            icon="hero-paper-airplane"
            label="Delivery Channels"
            active={String.starts_with?(@resolved_path, "/admin/settings/delivery")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/settings/notifications"}
            icon="hero-bell-alert"
            label="Routing Rules & Logs"
            active={String.starts_with?(@resolved_path, "/admin/settings/notifications")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/uptime/notifications"}
            icon="hero-clock"
            label="Legacy Uptime Policies"
            active={String.starts_with?(@resolved_path, "/admin/uptime/notifications")}
          />
        </RavnerWeb.DS.side_nav_group>
        <RavnerWeb.DS.side_nav_group title="Integrations & Keys">
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/settings"}
            icon="hero-wrench-screwdriver"
            label="Scanners & VCS Keys"
            active={@resolved_path == "/admin/settings"}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/settings/sso"}
            icon="hero-finger-print"
            label="Single Sign-On (OIDC)"
            active={String.starts_with?(@resolved_path, "/admin/settings/sso")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/settings/ticketing"}
            icon="hero-ticket"
            label="Issue Trackers"
            active={String.starts_with?(@resolved_path, "/admin/settings/ticketing")}
          />
        </RavnerWeb.DS.side_nav_group>
        <RavnerWeb.DS.side_nav_group title="Operations & System">
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/triage"}
            icon="hero-funnel"
            label="Asset Triage"
            active={String.starts_with?(@resolved_path, "/admin/triage")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/renewals"}
            icon="hero-calendar-days"
            label="Renewal Calendar"
            active={String.starts_with?(@resolved_path, "/admin/renewals")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/risk-exceptions"}
            icon="hero-document-check"
            label="Risk Exceptions"
            active={String.starts_with?(@resolved_path, "/admin/risk-exceptions")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/compliance"}
            icon="hero-clipboard-document-check"
            label="Compliance Readiness"
            active={String.starts_with?(@resolved_path, "/admin/compliance")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/reports/executive"}
            icon="hero-document-chart-bar"
            label="Executive Report"
            active={String.starts_with?(@resolved_path, "/admin/reports/executive")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/certificates"}
            icon="hero-lock-closed"
            label="SSL Certificates"
            active={String.starts_with?(@resolved_path, "/admin/certificates")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/domain-registrations"}
            icon="hero-globe-alt"
            label="Domain Registrations"
            active={String.starts_with?(@resolved_path, "/admin/domain-registrations")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/breach-findings"}
            icon="hero-shield-exclamation"
            label="Breach Findings"
            active={String.starts_with?(@resolved_path, "/admin/breach-findings")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/jobs"}
            icon="hero-queue-list"
            label="Background Jobs"
            active={String.starts_with?(@resolved_path, "/admin/jobs")}
          />
          <RavnerWeb.DS.side_nav_link
            to={~p"/admin/telemetry"}
            icon="hero-chart-bar-square"
            label="Telemetry & OTel"
            active={String.starts_with?(@resolved_path, "/admin/telemetry")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/settings/system"}
            icon="hero-cpu-chip"
            label="System Status"
            active={String.starts_with?(@resolved_path, "/admin/settings/system")}
          />
          <RavnerWeb.DS.side_nav_link
            :if={@is_admin?}
            to={~p"/admin/settings/backup"}
            icon="hero-archive-box"
            label="Backup & Restore"
            active={String.starts_with?(@resolved_path, "/admin/settings/backup")}
          />
        </RavnerWeb.DS.side_nav_group>
      </:sidebar>
      {render_slot(@inner_block)}
    </Layouts.section_shell>
    """
  end

  @doc """
  Page shell with a left section sidebar. The sidebar content comes from the `:sidebar` slot
  (built with `RavnerWeb.DS.side_nav_group` / `side_nav_link`).
  """
  attr(:flash, :map, required: true)
  attr(:current_scope, :map, default: nil)
  attr(:current_path, :string, default: "")
  attr(:label, :string, required: true, doc: "accessible name of the sidebar")
  attr(:sidebar_id, :string, default: "section-sidebar")
  slot(:sidebar, required: true)
  slot(:inner_block, required: true)

  def section_shell(assigns) do
    ~H"""
    <.app flash={@flash} current_scope={@current_scope} current_path={@current_path}>
      <div class="page-container flex gap-8 py-6">
        <aside
          id={@sidebar_id}
          aria-label={@label}
          phx-hook=".SectionSidebar"
          class="section-sidebar shrink-0 space-y-6 border-r border-(--border) pr-5"
        >
          {render_slot(@sidebar)}
          <div class="section-sidebar-foot mt-auto border-t border-(--border) pt-3">
            <button
              type="button"
              data-sidebar-toggle
              aria-controls={@sidebar_id}
              aria-expanded="true"
              aria-label="Collapse sidebar"
              class="section-sidebar-toggle flex w-full items-center gap-2 rounded-md px-2.5 py-2 text-xs text-(--muted) transition-colors hover:bg-(--surface-muted) hover:text-(--text-strong)"
            >
              <RavnerWeb.CoreComponents.icon
                name="hero-chevron-double-left"
                class="section-sidebar-chevron size-4 shrink-0"
              />
              <span class="side-nav-full">Collapse</span>
            </button>
          </div>
        </aside>
        <div class="min-w-0 flex-1">
          {render_slot(@inner_block)}
        </div>
      </div>
    </.app>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".SectionSidebar">
      export default {
        mounted() {
          const key = "section-sidebar-collapsed";
          const root = document.documentElement;
          this.sync = () => {
            const collapsed = root.dataset.sidebar === "collapsed";
            const btn = this.el.querySelector("[data-sidebar-toggle]");
            if (btn) {
              btn.setAttribute("aria-expanded", String(!collapsed));
              btn.setAttribute("aria-label", collapsed ? "Expand sidebar" : "Collapse sidebar");
            }
          };
          const apply = (collapsed) => {
            root.dataset.sidebar = collapsed ? "collapsed" : "expanded";
            this.sync();
          };
          const stored = localStorage.getItem(key);
          apply(stored === null ? window.innerWidth < 1024 : stored === "1");
          this.onClick = (e) => {
            if (!e.target.closest("[data-sidebar-toggle]")) return;
            const collapsed = root.dataset.sidebar !== "collapsed";
            localStorage.setItem(key, collapsed ? "1" : "0");
            apply(collapsed);
          };
          this.el.addEventListener("click", this.onClick);
        },
        updated() {
          this.sync();
        },
        destroyed() {
          this.el.removeEventListener("click", this.onClick);
        }
      }
    </script>
    """
  end

  @doc "Inventory section navigation for the section shell sidebar. `active` is the current item key."
  attr(:active, :atom, required: true)

  def inventory_sidebar(assigns) do
    ~H"""
    <RavnerWeb.DS.side_nav_group title="Inventory">
      <RavnerWeb.DS.side_nav_link
        to={~p"/domains"}
        icon="hero-globe-alt"
        label="Domains"
        active={@active == :domains}
      />
      <RavnerWeb.DS.side_nav_link
        to={~p"/ownership/landscape"}
        icon="hero-cube-transparent"
        label="Applications"
        active={@active == :applications}
      />
      <RavnerWeb.DS.side_nav_link
        to={~p"/admin/repositories"}
        icon="hero-code-bracket"
        label="Repositories"
        active={@active == :repositories}
      />
    </RavnerWeb.DS.side_nav_group>
    <RavnerWeb.DS.side_nav_group title="Operations">
      <RavnerWeb.DS.side_nav_link
        to={~p"/admin/triage"}
        icon="hero-funnel"
        label="Asset triage"
        active={@active == :triage}
      />
      <RavnerWeb.DS.side_nav_link
        to={~p"/admin/certificates"}
        icon="hero-lock-closed"
        label="SSL certificates"
        active={@active == :certificates}
      />
      <RavnerWeb.DS.side_nav_link
        to={~p"/uptime"}
        icon="hero-signal"
        label="Uptime"
        active={@active == :uptime}
      />
    </RavnerWeb.DS.side_nav_group>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.
  """
  attr(:flash, :map, required: true, doc: "the map of flash messages")
  attr(:id, :string, default: "flash-group", doc: "the optional id of flash container")

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
