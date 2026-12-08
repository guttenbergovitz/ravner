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
    <.top_nav current_scope={@current_scope} current_path={@resolved_path} />
    <main class="flex-1 pb-8">
      <.flash_group flash={@flash} />
      {render_slot(@inner_block)}
    </main>
    """
  end

  attr(:current_scope, :map, default: nil)
  attr(:current_path, :string, required: true)

  defp top_nav(assigns) do
    ~H"""
    <header
      id="app-header"
      class="border-b border-neutral-200 dark:border-neutral-700 dark:bg-neutral-900"
    >
      <nav
        aria-label="Main navigation"
        class="max-w-6xl mx-auto px-6 py-4 flex items-center justify-between"
      >
        <div class="flex items-center gap-10">
          <.link
            navigate={~p"/"}
            class="text-lg font-light tracking-[0.2em] uppercase shrink-0"
          >
            ravner
          </.link>

          <%= if @current_scope && @current_scope.user do %>
            <ul class="flex items-center gap-6 text-sm font-light tracking-wide">
              <li>
                <.link
                  id="nav-dashboard"
                  navigate={~p"/dashboard"}
                  class={nav_link_class(@current_path == "/dashboard")}
                >
                  Dashboard
                </.link>
              </li>

              <.inventory_dropdown
                current_scope={@current_scope}
                active?={inventory_active?(@current_path)}
              />

              <.governance_dropdown
                current_scope={@current_scope}
                active?={governance_active?(@current_path)}
              />

              <li>
                <.link
                  id="nav-uptime"
                  navigate={~p"/uptime"}
                  class={nav_link_class(String.starts_with?(@current_path, "/uptime"))}
                >
                  Uptime
                </.link>
              </li>

              <%= if @current_scope.user.role == :admin do %>
                <.admin_dropdown />
              <% end %>
            </ul>
          <% end %>
        </div>

        <div class="flex items-center gap-5 text-sm font-light tracking-wide">
          <button
            id="theme-toggle"
            phx-hook=".ThemeToggle"
            type="button"
            class="text-neutral-400 hover:text-neutral-700 dark:hover:text-neutral-200 transition-colors"
            title="Toggle theme"
            aria-label="Toggle dark mode"
          >
            <.icon name="hero-moon" class="w-4 h-4 block dark:hidden" />
            <.icon name="hero-sun" class="w-4 h-4 hidden dark:block" />
          </button>
          <%= if @current_scope && @current_scope.user do %>
            <.link
              href={~p"/users/settings"}
              class="flex items-center gap-1.5 text-neutral-400 hover:text-neutral-700 transition-colors"
              title="Account settings"
            >
              <.icon name="hero-user-circle" class="w-4 h-4" />
              <span class="hidden sm:inline">Account</span>
            </.link>
            <.link
              href={~p"/users/log-out"}
              method="delete"
              class="flex items-center gap-2 text-neutral-400 hover:text-neutral-700 transition-colors"
              title={"Log out #{@current_scope.user.email}"}
            >
              <.icon name="hero-arrow-right-on-rectangle" class="w-4 h-4" />
            </.link>
          <% else %>
            <.link href={~p"/users/log-in"} class="btn-line text-xs">
              Log in
            </.link>
          <% end %>
        </div>
      </nav>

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

      <script :type={Phoenix.LiveView.ColocatedHook} name=".Dropdown">
        export default {
          mounted() {
            const btn = this.el.querySelector("button");
            const menu = this.el.querySelector("[role=menu]");
            const items = () => menu.querySelectorAll("[role=menuitem]");

            const open = () => {
              menu.classList.remove("opacity-0", "invisible");
              menu.classList.add("opacity-100", "visible");
              btn.setAttribute("aria-expanded", "true");
            };

            const close = () => {
              menu.classList.add("opacity-0", "invisible");
              menu.classList.remove("opacity-100", "visible");
              btn.setAttribute("aria-expanded", "false");
            };

            btn.addEventListener("click", () => {
              btn.getAttribute("aria-expanded") === "true" ? close() : open();
            });

            btn.addEventListener("keydown", (e) => {
              if (e.key === "ArrowDown" || e.key === "Enter" || e.key === " ") {
                e.preventDefault();
                open();
                items()[0]?.focus();
              }
            });

            menu.addEventListener("click", (e) => {
              if (e.target.closest("[role=menuitem]")) close();
            });

            menu.addEventListener("keydown", (e) => {
              const all = [...items()];
              const idx = all.indexOf(e.target);
              if (e.key === "Escape") { close(); btn.focus(); }
              else if (e.key === "ArrowDown") { e.preventDefault(); (all[idx + 1] || all[0]).focus(); }
              else if (e.key === "ArrowUp") { e.preventDefault(); idx > 0 ? all[idx - 1].focus() : btn.focus(); }
              else if (e.key === "Home") { e.preventDefault(); all[0]?.focus(); }
              else if (e.key === "End") { e.preventDefault(); all[all.length - 1]?.focus(); }
            });

            this.el.addEventListener("focusout", () => {
              requestAnimationFrame(() => {
                if (!this.el.contains(document.activeElement)) close();
              });
            });

            this.onDocClick = (e) => {
              if (!this.el.contains(e.target)) close();
            };
            document.addEventListener("click", this.onDocClick);
          },
          destroyed() {
            if (this.onDocClick) document.removeEventListener("click", this.onDocClick);
          }
        }
      </script>
    </header>
    """
  end

  attr(:current_scope, :map, required: true)
  attr(:active?, :boolean, required: true)

  defp inventory_dropdown(assigns) do
    ~H"""
    <li class="relative" id="inventory-dropdown" phx-hook=".Dropdown">
      <button
        type="button"
        class={[
          "hover:text-neutral-500 transition-colors cursor-pointer flex items-center gap-1",
          active_text_class(@active?)
        ]}
        aria-expanded="false"
        aria-haspopup="true"
        aria-controls="inventory-dropdown-menu"
      >
        Inventory <.icon name="hero-chevron-down" class="w-3 h-3" />
      </button>
      <div
        id="inventory-dropdown-menu"
        class="absolute top-full left-0 mt-1 w-48 border border-neutral-200 bg-white opacity-0 invisible transition-all duration-150 z-50 dark:border-neutral-700 dark:bg-neutral-800 shadow-md"
        role="menu"
      >
        <.link
          id="nav-domains"
          navigate={~p"/domains"}
          role="menuitem"
          tabindex="-1"
          class="block px-4 py-2 text-xs hover:bg-neutral-50 transition-colors border-b border-neutral-100 dark:hover:bg-neutral-700 dark:border-neutral-700"
        >
          <.icon name="hero-globe-alt" class="w-3.5 h-3.5 inline mr-1 text-neutral-400" /> Domains
        </.link>
        <.link
          navigate={~p"/ownership/landscape"}
          role="menuitem"
          tabindex="-1"
          class="block px-4 py-2 text-xs hover:bg-neutral-50 transition-colors border-b border-neutral-100 dark:hover:bg-neutral-700 dark:border-neutral-700"
        >
          <.icon
            name="hero-cube-transparent"
            class="w-3.5 h-3.5 inline mr-1 text-neutral-400"
          /> Applications
        </.link>
        <%= if @current_scope.user.role in [:admin, :editor] do %>
          <.link
            navigate={~p"/admin/repositories"}
            role="menuitem"
            tabindex="-1"
            class="block px-4 py-2 text-xs hover:bg-neutral-50 transition-colors border-b border-neutral-100 dark:hover:bg-neutral-700 dark:border-neutral-700"
          >
            <.icon
              name="hero-code-bracket"
              class="w-3.5 h-3.5 inline mr-1 text-neutral-400"
            /> Repositories
          </.link>
          <.link
            navigate={~p"/admin/triage"}
            role="menuitem"
            tabindex="-1"
            class="block px-4 py-2 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
          >
            <.icon
              name="hero-funnel"
              class="w-3.5 h-3.5 inline mr-1 text-neutral-400"
            /> Asset Triage
          </.link>
        <% end %>
      </div>
    </li>
    """
  end

  attr(:current_scope, :any, required: true)
  attr(:active?, :boolean, required: true)

  defp governance_dropdown(assigns) do
    ~H"""
    <li class="relative" id="governance-dropdown" phx-hook=".Dropdown">
      <button
        type="button"
        class={[
          "hover:text-neutral-500 transition-colors cursor-pointer flex items-center gap-1",
          active_text_class(@active?)
        ]}
        aria-expanded="false"
        aria-haspopup="true"
        aria-controls="governance-dropdown-menu"
      >
        Governance <.icon name="hero-chevron-down" class="w-3 h-3" />
      </button>
      <div
        id="governance-dropdown-menu"
        class="absolute top-full left-0 mt-1 w-60 border border-neutral-200 bg-white opacity-0 invisible transition-all duration-150 z-50 dark:border-neutral-700 dark:bg-neutral-800 shadow-md py-1.5"
        role="menu"
      >
        <div class="px-4 py-1 text-4xs uppercase tracking-widest text-neutral-400">
          Ownership &amp; Architecture
        </div>
        <.link
          navigate={~p"/ownership/landscape"}
          role="menuitem"
          tabindex="-1"
          class="block px-4 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon
            name="hero-squares-plus"
            class="w-3.5 h-3.5 inline mr-1.5 text-neutral-400"
          /> Digital Landscape (BDAT)
        </.link>
        <.link
          id="nav-ownership"
          navigate={~p"/ownership"}
          role="menuitem"
          tabindex="-1"
          class="block px-4 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon
            name="hero-building-office"
            class="w-3.5 h-3.5 inline mr-1.5 text-neutral-400"
          /> Brands &amp; Organizations
        </.link>
        <.link
          navigate={~p"/ownership/delivery"}
          role="menuitem"
          tabindex="-1"
          class="block px-4 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-briefcase" class="w-3.5 h-3.5 inline mr-1.5 text-neutral-400" />
          Delivery &amp; PM Hierarchy
        </.link>

        <%= if @current_scope.user.role in [:admin, :editor] do %>
          <div class="border-t border-neutral-100 dark:border-neutral-700 my-1.5"></div>
          <div class="px-4 py-1 text-4xs uppercase tracking-widest text-neutral-400">
            Compliance &amp; Risk
          </div>
          <.link
            id="nav-governance-compliance"
            navigate={~p"/admin/compliance"}
            role="menuitem"
            tabindex="-1"
            class="block px-4 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
          >
            <.icon
              name="hero-clipboard-document-check"
              class="w-3.5 h-3.5 inline mr-1.5 text-neutral-400"
            /> Compliance Readiness
          </.link>
          <.link
            id="nav-governance-risk-exceptions"
            navigate={~p"/admin/risk-exceptions"}
            role="menuitem"
            tabindex="-1"
            class="block px-4 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
          >
            <.icon name="hero-shield-exclamation" class="w-3.5 h-3.5 inline mr-1.5 text-neutral-400" />
            Risk Exceptions
          </.link>
          <.link
            id="nav-governance-renewals"
            navigate={~p"/admin/renewals"}
            role="menuitem"
            tabindex="-1"
            class="block px-4 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
          >
            <.icon name="hero-calendar-days" class="w-3.5 h-3.5 inline mr-1.5 text-neutral-400" />
            Renewal Calendar
          </.link>
          <.link
            id="nav-governance-executive"
            navigate={~p"/admin/reports/executive"}
            role="menuitem"
            tabindex="-1"
            class="block px-4 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
          >
            <.icon name="hero-document-chart-bar" class="w-3.5 h-3.5 inline mr-1.5 text-neutral-400" />
            Executive Report
          </.link>
        <% end %>
      </div>
    </li>
    """
  end

  defp admin_dropdown(assigns) do
    ~H"""
    <li class="relative" id="admin-dropdown" phx-hook=".Dropdown">
      <button
        type="button"
        class="hover:text-neutral-500 transition-colors cursor-pointer flex items-center gap-1"
        aria-expanded="false"
        aria-haspopup="true"
        aria-controls="admin-dropdown-menu"
      >
        Admin <.icon name="hero-chevron-down" class="w-3 h-3" />
      </button>
      <div
        id="admin-dropdown-menu"
        class="absolute top-full left-0 mt-1 w-60 border border-neutral-200 bg-white opacity-0 invisible transition-all duration-150 z-50 dark:border-neutral-700 dark:bg-neutral-800 shadow-md py-2"
        role="menu"
      >
        <div class="px-3.5 py-1 text-4xs uppercase font-mono tracking-widest text-neutral-400">
          People &amp; Access
        </div>
        <.link
          navigate={~p"/admin/users"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-users" class="w-3.5 h-3.5 text-neutral-400" /> Users &amp; Logins
        </.link>
        <.link
          navigate={~p"/admin/people"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-identification" class="w-3.5 h-3.5 text-neutral-400" /> People Directory
        </.link>
        <.link
          navigate={~p"/admin/invites"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-envelope-open" class="w-3.5 h-3.5 text-neutral-400" /> Invites
        </.link>

        <div class="my-1.5 border-t border-neutral-100 dark:border-neutral-700"></div>
        <div class="px-3.5 py-1 text-4xs uppercase font-mono tracking-widest text-neutral-400">
          Notifications &amp; Delivery
        </div>
        <.link
          navigate={~p"/admin/settings/delivery"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-paper-airplane" class="w-3.5 h-3.5 text-neutral-400" /> Delivery Channels
        </.link>
        <.link
          navigate={~p"/admin/settings/notifications"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-bell-alert" class="w-3.5 h-3.5 text-neutral-400" />
          Routing Rules &amp; Logs
        </.link>

        <div class="my-1.5 border-t border-neutral-100 dark:border-neutral-700"></div>
        <div class="px-3.5 py-1 text-4xs uppercase font-mono tracking-widest text-neutral-400">
          Integrations &amp; API
        </div>
        <.link
          navigate={~p"/admin/settings"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-wrench-screwdriver" class="w-3.5 h-3.5 text-neutral-400" />
          Integrations &amp; Keys
        </.link>
        <.link
          navigate={~p"/admin/api-tokens"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-key" class="w-3.5 h-3.5 text-neutral-400" /> API Tokens
        </.link>
        <.link
          href={~p"/api/swagger-ui"}
          target="_blank"
          role="menuitem"
          tabindex="-1"
          class="flex items-center justify-between px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700 text-blue-600 dark:text-blue-400"
        >
          <span class="flex items-center gap-2">
            <.icon name="hero-code-bracket-square" class="w-3.5 h-3.5" /> REST API
          </span>
          <span class="text-4xs uppercase font-mono px-1 py-0.5 bg-blue-50 dark:bg-blue-900/50">
            OpenAPI
          </span>
        </.link>

        <div class="my-1.5 border-t border-neutral-100 dark:border-neutral-700"></div>
        <div class="px-3.5 py-1 text-4xs uppercase font-mono tracking-widest text-neutral-400">
          Operations &amp; Security
        </div>
        <.link
          navigate={~p"/admin/triage"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-funnel" class="w-3.5 h-3.5 text-neutral-400" /> Asset Triage
        </.link>
        <.link
          navigate={~p"/admin/jobs"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-queue-list" class="w-3.5 h-3.5 text-neutral-400" /> Jobs &amp; System
        </.link>
        <.link
          navigate={~p"/admin/breach-findings"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-shield-exclamation" class="w-3.5 h-3.5 text-neutral-400" />
          Breach Findings
        </.link>
        <.link
          navigate={~p"/admin/certificates"}
          role="menuitem"
          tabindex="-1"
          class="flex items-center gap-2 px-3.5 py-1.5 text-xs hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700"
        >
          <.icon name="hero-lock-closed" class="w-3.5 h-3.5 text-neutral-400" />
          SSL &amp; Registrations
        </.link>
      </div>
    </li>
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
    <.app flash={@flash} current_scope={@current_scope} current_path={@current_path}>
      <div class="max-w-7xl mx-auto px-4 sm:px-6 py-6 flex flex-col lg:flex-row gap-8">
        <aside
          id="admin-sidebar"
          class="w-full lg:w-56 shrink-0 border-b lg:border-b-0 lg:border-r border-neutral-200 dark:border-neutral-800 pb-6 lg:pb-0 lg:pr-6 space-y-6"
        >
          <%!-- 1. People & Access --%>
          <div>
            <div class="text-4xs uppercase font-mono tracking-widest text-neutral-400 mb-2 px-2">
              People &amp; Access
            </div>
            <nav class="space-y-0.5">
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/users"}
                icon="hero-users"
                label="Users & Logins"
                active={String.starts_with?(@resolved_path, "/admin/users")}
              />
              <.admin_nav_link
                to={~p"/admin/people"}
                icon="hero-identification"
                label="People Directory"
                active={String.starts_with?(@resolved_path, "/admin/people")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/invites"}
                icon="hero-envelope-open"
                label="Invites"
                active={String.starts_with?(@resolved_path, "/admin/invites")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/api-tokens"}
                icon="hero-key"
                label="API Tokens"
                active={String.starts_with?(@resolved_path, "/admin/api-tokens")}
              />
            </nav>
          </div>

          <%!-- 2. Notifications & Delivery --%>
          <div :if={@is_admin?}>
            <div class="text-4xs uppercase font-mono tracking-widest text-neutral-400 mb-2 px-2">
              Notifications &amp; Delivery
            </div>
            <nav class="space-y-0.5">
              <.admin_nav_link
                to={~p"/admin/settings/delivery"}
                icon="hero-paper-airplane"
                label="Delivery Channels"
                active={String.starts_with?(@resolved_path, "/admin/settings/delivery")}
              />
              <.admin_nav_link
                to={~p"/admin/settings/notifications"}
                icon="hero-bell-alert"
                label="Routing Rules & Logs"
                active={String.starts_with?(@resolved_path, "/admin/settings/notifications")}
              />
              <.admin_nav_link
                to={~p"/admin/uptime/notifications"}
                icon="hero-clock"
                label="Legacy Uptime Policies"
                active={String.starts_with?(@resolved_path, "/admin/uptime/notifications")}
              />
            </nav>
          </div>

          <%!-- 3. Integrations & API Keys --%>
          <div :if={@is_admin?}>
            <div class="text-4xs uppercase font-mono tracking-widest text-neutral-400 mb-2 px-2">
              Integrations &amp; Keys
            </div>
            <nav class="space-y-0.5">
              <.admin_nav_link
                to={~p"/admin/settings"}
                icon="hero-wrench-screwdriver"
                label="Scanners & VCS Keys"
                active={@resolved_path == "/admin/settings"}
              />
              <.admin_nav_link
                to={~p"/admin/settings/sso"}
                icon="hero-finger-print"
                label="Single Sign-On (OIDC)"
                active={String.starts_with?(@resolved_path, "/admin/settings/sso")}
              />
              <.admin_nav_link
                to={~p"/admin/settings/ticketing"}
                icon="hero-ticket"
                label="Issue Trackers"
                active={String.starts_with?(@resolved_path, "/admin/settings/ticketing")}
              />
            </nav>
          </div>

          <%!-- 4. Operations & System --%>
          <div>
            <div class="text-4xs uppercase font-mono tracking-widest text-neutral-400 mb-2 px-2">
              Operations &amp; System
            </div>
            <nav class="space-y-0.5">
              <.admin_nav_link
                to={~p"/admin/triage"}
                icon="hero-funnel"
                label="Asset Triage"
                active={String.starts_with?(@resolved_path, "/admin/triage")}
              />
              <.admin_nav_link
                to={~p"/admin/renewals"}
                icon="hero-calendar-days"
                label="Renewal Calendar"
                active={String.starts_with?(@resolved_path, "/admin/renewals")}
              />
              <.admin_nav_link
                to={~p"/admin/risk-exceptions"}
                icon="hero-document-check"
                label="Risk Exceptions"
                active={String.starts_with?(@resolved_path, "/admin/risk-exceptions")}
              />
              <.admin_nav_link
                to={~p"/admin/compliance"}
                icon="hero-clipboard-document-check"
                label="Compliance Readiness"
                active={String.starts_with?(@resolved_path, "/admin/compliance")}
              />
              <.admin_nav_link
                to={~p"/admin/reports/executive"}
                icon="hero-document-chart-bar"
                label="Executive Report"
                active={String.starts_with?(@resolved_path, "/admin/reports/executive")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/certificates"}
                icon="hero-lock-closed"
                label="SSL Certificates"
                active={String.starts_with?(@resolved_path, "/admin/certificates")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/domain-registrations"}
                icon="hero-globe-alt"
                label="Domain Registrations"
                active={String.starts_with?(@resolved_path, "/admin/domain-registrations")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/breach-findings"}
                icon="hero-shield-exclamation"
                label="Breach Findings"
                active={String.starts_with?(@resolved_path, "/admin/breach-findings")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/jobs"}
                icon="hero-queue-list"
                label="Background Jobs"
                active={String.starts_with?(@resolved_path, "/admin/jobs")}
              />
              <.admin_nav_link
                to={~p"/admin/telemetry"}
                icon="hero-chart-bar-square"
                label="Telemetry & OTel"
                active={String.starts_with?(@resolved_path, "/admin/telemetry")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/settings/system"}
                icon="hero-cpu-chip"
                label="System Status"
                active={String.starts_with?(@resolved_path, "/admin/settings/system")}
              />
              <.admin_nav_link
                :if={@is_admin?}
                to={~p"/admin/settings/backup"}
                icon="hero-archive-box"
                label="Backup & Restore"
                active={String.starts_with?(@resolved_path, "/admin/settings/backup")}
              />
            </nav>
          </div>
        </aside>

        <div class="flex-1 min-w-0">
          {render_slot(@inner_block)}
        </div>
      </div>
    </.app>
    """
  end

  attr(:to, :string, required: true)
  attr(:icon, :string, required: true)
  attr(:label, :string, required: true)
  attr(:active, :boolean, default: false)

  defp admin_nav_link(assigns) do
    ~H"""
    <.link
      navigate={@to}
      class={[
        "flex items-center gap-2 px-2.5 py-1.5 text-xs rounded-md transition-colors",
        @active &&
          "bg-neutral-900 text-white font-medium dark:bg-neutral-100 dark:text-neutral-900",
        !@active &&
          "text-neutral-600 hover:bg-neutral-100 hover:text-neutral-900 dark:text-neutral-400 dark:hover:bg-neutral-800 dark:hover:text-neutral-100"
      ]}
    >
      <.icon name={@icon} class="w-3.5 h-3.5 shrink-0 opacity-80" />
      <span class="truncate">{@label}</span>
    </.link>
    """
  end

  defp inventory_active?(path) do
    String.starts_with?(path, "/domains") ||
      String.starts_with?(path, "/admin/repositories") ||
      String.starts_with?(path, "/admin/triage") ||
      String.starts_with?(path, "/ownership/applications")
  end

  defp governance_active?(path) do
    (String.starts_with?(path, "/ownership") &&
       not String.starts_with?(path, "/ownership/applications")) ||
      String.starts_with?(path, "/admin/compliance") ||
      String.starts_with?(path, "/admin/risk-exceptions") ||
      String.starts_with?(path, "/admin/renewals") ||
      String.starts_with?(path, "/admin/reports/executive")
  end

  defp nav_link_class(active?) do
    ["hover:text-neutral-500 transition-colors", active_text_class(active?)]
  end

  defp active_text_class(true), do: "text-neutral-900 dark:text-neutral-100 font-normal"
  defp active_text_class(false), do: "text-neutral-600 dark:text-neutral-400"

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
