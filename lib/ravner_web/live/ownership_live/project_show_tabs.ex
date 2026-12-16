defmodule RavnerWeb.OwnershipLive.ProjectShowTabs do
  @moduledoc """
  Tab body components extracted from `RavnerWeb.OwnershipLive.ProjectShow`:
  - `team_tab/1`
  - `repositories_tab/1`
  - `domains_tab/1`
  - `landscape_tab/1` (hosts the `.MermaidRenderer` colocated hook)
  """

  use RavnerWeb, :html

  import RavnerWeb.DomainComponents, only: [format_relative_timestamp: 1]

  @doc "Renders the Project Leadership and Technical Team Roster tab."
  attr :can_manage?, :boolean, required: true
  attr :project, :map, required: true
  attr :search_query, :string, required: true
  attr :team, :list, required: true

  def team_tab(assigns) do
    ~H"""
    <div class="space-y-10">
      <RavnerWeb.DS.section_header
        title="Project leadership"
        link_label={if @can_manage?, do: "Change leadership"}
        link_navigate={if @can_manage?, do: ~p"/admin/projects/#{@project.id}/edit"}
      />
      <div class="grid grid-cols-1 gap-4 md:grid-cols-2">
        <RavnerWeb.DS.panel title="Project manager" eyebrow="Delivery lead">
          <.leader person={@project.project_manager} missing="No project manager assigned" />
        </RavnerWeb.DS.panel>
        <RavnerWeb.DS.panel title="Product owner" eyebrow="Client lead">
          <.leader person={@project.product_owner} missing="No product owner assigned" />
        </RavnerWeb.DS.panel>
      </div>

      <RavnerWeb.DS.section_header
        title="Technical team roster"
        link_label={if @can_manage?, do: "Manage roster"}
        link_navigate={if @can_manage?, do: ~p"/admin/projects/#{@project.id}/edit"}
      />

      <%= cond do %>
        <% @team == [] and @search_query != "" -> %>
          <RavnerWeb.DS.empty_block>
            <p class="text-sm text-(--muted)">No team members matching "{@search_query}".</p>
            <div class="mt-4">
              <RavnerWeb.DS.button size={:xs} phx-click="search" phx-value-query="">
                Clear search
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% @team == [] -> %>
          <RavnerWeb.DS.empty_block>
            <.icon name="hero-users" class="mx-auto mb-4 h-10 w-10 text-(--muted)" />
            <p class="text-sm font-semibold text-(--text-strong)">No technical team members yet</p>
            <p class="mx-auto mt-1 max-w-md text-xs text-(--muted)">
              Assign specialists (developers, QA, DevOps, security, designers) to the roster.
            </p>
            <div class="mt-4">
              <RavnerWeb.DS.text_link navigate={~p"/admin/projects/#{@project.id}/edit"}>
                Manage roster
              </RavnerWeb.DS.text_link>
            </div>
          </RavnerWeb.DS.empty_block>
        <% true -> %>
          <RavnerWeb.DS.card class="divide-y divide-(--border) overflow-hidden">
            <RavnerWeb.DS.person_row
              :for={member <- @team}
              navigate={~p"/ownership/people/#{member.person_id}"}
              initials={RavnerWeb.DS.initials(member.first_name, member.last_name)}
              name={"#{member.first_name} #{member.last_name}"}
              class="px-5 py-4"
            >
              <:meta>
                {[member.title, member.email] |> Enum.reject(&is_nil/1) |> Enum.join(" · ")}
              </:meta>
              <:trailing>
                <RavnerWeb.DS.tag>{member.role}</RavnerWeb.DS.tag>
                <.icon
                  name="hero-chevron-right"
                  class="h-4 w-4 text-(--muted) transition-colors group-hover:text-(--text)"
                />
              </:trailing>
            </RavnerWeb.DS.person_row>
          </RavnerWeb.DS.card>
      <% end %>
    </div>
    """
  end

  attr :person, :map, default: nil
  attr :missing, :string, required: true

  defp leader(%{person: nil} = assigns) do
    ~H"""
    <p class="text-sm text-(--muted)">{@missing}</p>
    """
  end

  defp leader(assigns) do
    ~H"""
    <RavnerWeb.DS.person_row
      navigate={~p"/ownership/people/#{@person.id}"}
      initials={RavnerWeb.DS.initials(@person.first_name, @person.last_name)}
      name={"#{@person.first_name} #{@person.last_name}"}
      active={true}
    >
      <:meta>{@person.email}</:meta>
    </RavnerWeb.DS.person_row>
    """
  end

  @doc "Renders the Linked Repositories tab with repository cards and SBOM export actions."
  attr :can_manage?, :boolean, required: true
  attr :project, :map, required: true
  attr :repositories, :list, required: true
  attr :people, :list, default: []
  attr :search_query, :string, required: true

  def repositories_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <RavnerWeb.DS.section_header title="Linked repositories">
        <:actions>
          <RavnerWeb.DS.link_button
            :if={@repositories != [] and @can_manage?}
            href={~p"/admin/projects/#{@project.id}/sbom.cdx.json"}
            id="btn-export-project-sbom"
            title="Export aggregated CycloneDX 1.5 SBOM for all project repositories"
            size={:sm}
          >
            <.icon name="hero-arrow-down-tray" class="h-3.5 w-3.5" /> Export SBOM
          </RavnerWeb.DS.link_button>
          <RavnerWeb.DS.button
            :if={@can_manage?}
            size={:sm}
            phx-click="open_link_repo"
            id="open-link-repo-btn"
          >
            <.icon name="hero-plus" class="h-3.5 w-3.5" /> Link repository
          </RavnerWeb.DS.button>
        </:actions>
      </RavnerWeb.DS.section_header>

      <%= cond do %>
        <% @repositories == [] and @search_query != "" -> %>
          <RavnerWeb.DS.empty_block>
            <p class="text-sm text-(--muted)">No repositories matching "{@search_query}".</p>
            <div class="mt-4">
              <RavnerWeb.DS.button size={:xs} phx-click="search" phx-value-query="">
                Clear search
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% @repositories == [] -> %>
          <RavnerWeb.DS.empty_block>
            <.icon name="hero-code-bracket" class="mx-auto mb-4 h-10 w-10 text-(--muted)" />
            <p class="text-sm font-semibold text-(--text-strong)">No repositories linked</p>
            <p class="mx-auto mt-1 max-w-md text-xs text-(--muted)">
              Link Bitbucket, GitHub or GitLab repositories to monitor commits, tech stack and
              vulnerabilities for this project.
            </p>
            <div :if={@can_manage?} class="mt-4">
              <RavnerWeb.DS.button size={:sm} phx-click="open_link_repo" id="empty-link-repo-btn">
                <.icon name="hero-plus" class="h-3.5 w-3.5" /> Link your first repository
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% true -> %>
          <RavnerWeb.DS.card class="divide-y divide-(--border) overflow-hidden">
            <div
              :for={repo <- @repositories}
              id={"repo-card-#{repo.id}"}
              class="flex items-start justify-between gap-4 px-5 py-4 transition-colors hover:bg-(--surface-muted)"
            >
              <div class="flex min-w-0 flex-1 items-start gap-3.5">
                <span class="flex h-9 w-9 shrink-0 items-center justify-center rounded-md bg-(--surface-muted)">
                  <.icon name="hero-code-bracket-square" class="h-5 w-5 text-(--muted)" />
                </span>

                <div class="min-w-0 flex-1">
                  <div class="flex flex-wrap items-center gap-2">
                    <a
                      href={repo.url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="inline-flex items-center gap-1 text-sm font-semibold text-(--text-strong) hover:text-(--accent-hover)"
                    >
                      {repo.external_id || repo.url}
                      <.icon name="hero-arrow-top-right-on-square" class="h-3.5 w-3.5 opacity-60" />
                    </a>

                    <RavnerWeb.DS.tag>{repo.provider || "git"}</RavnerWeb.DS.tag>
                    <RavnerWeb.DS.tag>{repo.kind}</RavnerWeb.DS.tag>

                    <%= if @can_manage? do %>
                      <form
                        id={"repo-owner-form-#{repo.id}"}
                        phx-change="set_repo_technical_owner"
                        class="inline-flex items-center"
                      >
                        <input type="hidden" name="repo_id" value={repo.id} />
                        <RavnerWeb.DS.select
                          id={"repo-owner-select-#{repo.id}"}
                          name="technical_owner_id"
                          compact
                          prompt="No technical owner"
                          value={repo.technical_owner_id}
                          options={Enum.map(@people, &{"#{&1.first_name} #{&1.last_name}", &1.id})}
                          title="Technical owner / maintainer"
                        />
                      </form>
                    <% else %>
                      <%= if match?(%Ravner.Inventory.Person{}, repo.technical_owner) do %>
                        <.link navigate={~p"/ownership/people/#{repo.technical_owner.id}"}>
                          <RavnerWeb.DS.tag>
                            <.icon name="hero-wrench-screwdriver" class="h-3 w-3" />
                            {repo.technical_owner.first_name} {repo.technical_owner.last_name}
                          </RavnerWeb.DS.tag>
                        </.link>
                      <% end %>
                    <% end %>

                    <%= if repo.domain_id && match?(%Ravner.Domains.Domain{}, repo.domain) do %>
                      <.link
                        navigate={~p"/domains/#{repo.domain.id}"}
                        title={
                          if repo.is_primary,
                            do: "Primary repository for domain #{repo.domain.name}",
                            else: "Attached to domain #{repo.domain.name}"
                        }
                      >
                        <RavnerWeb.DS.tag tone={if repo.is_primary, do: "active", else: "neutral"}>
                          <.icon name="hero-globe-alt" class="h-3 w-3" />
                          {repo.domain.name}
                          <span :if={repo.is_primary}>(primary)</span>
                        </RavnerWeb.DS.tag>
                      </.link>
                    <% else %>
                      <RavnerWeb.DS.tag title="Direct project repository (shared across project domains)">
                        <.icon name="hero-folder" class="h-3 w-3" /> Project-wide
                      </RavnerWeb.DS.tag>
                    <% end %>

                    <%= case repo.scan_status do %>
                      <% "clean" -> %>
                        <RavnerWeb.DS.status_badge
                          tone={:success}
                          title="No known dependency vulnerabilities"
                        >
                          Clean
                        </RavnerWeb.DS.status_badge>
                      <% "vulnerable" -> %>
                        <RavnerWeb.DS.button
                          size={:xs}
                          phx-click="view_repo_vulnerabilities"
                          phx-value-id={repo.id}
                          title={"#{repo.vulnerability_count} vulnerabilities detected. Open details."}
                        >
                          <.icon name="hero-shield-exclamation" class="h-3 w-3" />
                          {repo.vulnerability_count} CVEs
                          <span :if={repo.critical_vuln_count > 0}>
                            ({repo.critical_vuln_count} critical)
                          </span>
                        </RavnerWeb.DS.button>
                      <% "scanning" -> %>
                        <RavnerWeb.DS.status_badge tone={:info}>
                          <.icon name="hero-arrow-path" class="h-3 w-3 animate-spin" /> Scanning
                        </RavnerWeb.DS.status_badge>
                      <% _ -> %>
                        <RavnerWeb.DS.status_badge
                          tone={:neutral}
                          title="Dependencies not yet scanned for CVEs"
                        >
                          Unscanned
                        </RavnerWeb.DS.status_badge>
                    <% end %>

                    <RavnerWeb.DS.status_badge :if={(repo.secrets_count || 0) > 0} tone={:warning}>
                      {repo.secrets_count} exposed secrets
                    </RavnerWeb.DS.status_badge>
                  </div>

                  <%= if repo.last_commit_hash do %>
                    <div class="mt-2 flex flex-wrap items-center gap-2 text-xs text-(--muted)">
                      <RavnerWeb.DS.tag>{String.slice(repo.last_commit_hash, 0, 7)}</RavnerWeb.DS.tag>
                      <span class="max-w-sm truncate text-(--text) sm:max-w-md">
                        {repo.last_commit_message}
                      </span>
                      <span>
                        by {repo.last_commit_author || "committer"}
                        <span :if={repo.last_commit_at}>
                          · {format_relative_timestamp(repo.last_commit_at)}
                        </span>
                      </span>
                    </div>
                  <% else %>
                    <p class="mt-2 flex items-center gap-1.5 text-xs text-(--muted)">
                      <.icon name="hero-clock" class="h-3 w-3" /> No commit history synced yet
                    </p>
                  <% end %>

                  <div
                    :if={repo.technology || repo.main_language}
                    class="mt-2.5 flex flex-wrap items-center gap-1.5"
                  >
                    <span class="text-xs text-(--muted)">Tech</span>
                    <RavnerWeb.DS.tag :for={
                      tech <-
                        String.split(repo.technology || repo.main_language || "", ",", trim: true)
                    }>
                      {String.trim(tech)}
                    </RavnerWeb.DS.tag>
                  </div>

                  <p :if={repo.notes} class="mt-1.5 line-clamp-2 text-xs text-(--muted)">
                    {repo.notes}
                  </p>
                </div>
              </div>

              <div :if={@can_manage?} class="flex shrink-0 items-center gap-1">
                <RavnerWeb.DS.button
                  size={:xs}
                  id={"scan-repo-#{repo.id}"}
                  phx-click="scan_repo"
                  phx-value-id={repo.id}
                  title="Scan dependencies for CVEs via OSV.dev"
                  aria-label="Scan dependencies"
                >
                  <.icon name="hero-shield-check" class="h-4 w-4" />
                </RavnerWeb.DS.button>
                <RavnerWeb.DS.button
                  size={:xs}
                  phx-click="sync_repo"
                  phx-value-id={repo.id}
                  title="Sync commits and tech stack"
                  aria-label="Sync commits and tech stack"
                >
                  <.icon name="hero-arrow-path" class="h-4 w-4" />
                </RavnerWeb.DS.button>
                <RavnerWeb.DS.link_button
                  size={:xs}
                  href={~p"/admin/repositories/#{repo.id}/sbom.cdx.json"}
                  id={"export-sbom-repo-#{repo.id}"}
                  title="Download CycloneDX 1.5 SBOM"
                  aria-label="Download CycloneDX SBOM"
                >
                  <.icon name="hero-arrow-down-tray" class="h-4 w-4" />
                </RavnerWeb.DS.link_button>
                <RavnerWeb.DS.button
                  size={:xs}
                  phx-click="unlink_repo"
                  phx-value-id={repo.id}
                  data-confirm="Unlink this repository from the project?"
                  title="Unlink repository"
                  aria-label="Unlink repository"
                >
                  <.icon name="hero-trash" class="h-4 w-4" />
                </RavnerWeb.DS.button>
              </div>
            </div>
          </RavnerWeb.DS.card>
      <% end %>
    </div>
    """
  end

  @doc "Renders the Assigned Domains tab."
  attr :can_manage?, :boolean, required: true
  attr :domains, :list, required: true
  attr :project, :map, required: true
  attr :search_query, :string, required: true

  def domains_tab(assigns) do
    ~H"""
    <div class="space-y-6">
      <RavnerWeb.DS.section_header title="Assigned domains">
        <:actions>
          <RavnerWeb.DS.button
            :if={@can_manage?}
            size={:sm}
            phx-click="open_assign_domain"
            id="open-assign-domain-btn"
          >
            <.icon name="hero-plus" class="h-3.5 w-3.5" /> Assign domain
          </RavnerWeb.DS.button>
        </:actions>
      </RavnerWeb.DS.section_header>

      <%= cond do %>
        <% @domains == [] and @search_query != "" -> %>
          <RavnerWeb.DS.empty_block>
            <p class="text-sm text-(--muted)">No domains matching "{@search_query}".</p>
            <div class="mt-4">
              <RavnerWeb.DS.button size={:xs} phx-click="search" phx-value-query="">
                Clear search
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% @domains == [] -> %>
          <RavnerWeb.DS.empty_block>
            <.icon name="hero-globe-alt" class="mx-auto mb-4 h-10 w-10 text-(--muted)" />
            <p class="text-sm font-semibold text-(--text-strong)">No domains assigned</p>
            <p class="mx-auto mt-1 max-w-md text-xs text-(--muted)">
              Domains linked to this project inherit its governance policies and leadership (PM and PO).
            </p>
            <div :if={@can_manage?} class="mt-4">
              <RavnerWeb.DS.button size={:sm} phx-click="open_assign_domain">
                <.icon name="hero-plus" class="h-3.5 w-3.5" /> Assign domain
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% true -> %>
          <RavnerWeb.DS.card class="divide-y divide-(--border) overflow-hidden">
            <div
              :for={domain <- @domains}
              class="group flex items-center justify-between gap-4 px-5 py-4 transition-colors hover:bg-(--surface-muted)"
            >
              <div class="min-w-0 flex-1">
                <.link
                  navigate={~p"/domains/#{domain.id}"}
                  class="text-sm font-semibold text-(--text-strong) hover:text-(--accent-hover)"
                >
                  {domain.name}
                </.link>
                <div class="mt-1 flex flex-wrap items-center gap-2">
                  <RavnerWeb.DS.status_badge :if={!domain.has_custom_contacts?} tone={:success}>
                    Inherits PM and PO
                  </RavnerWeb.DS.status_badge>
                  <RavnerWeb.DS.tag :if={domain.has_custom_contacts?}>
                    Custom contacts
                  </RavnerWeb.DS.tag>
                  <RavnerWeb.DS.tag :if={domain.lifecycle_state}>
                    {domain.lifecycle_state}
                  </RavnerWeb.DS.tag>
                </div>
              </div>
              <div class="flex shrink-0 items-center gap-1">
                <RavnerWeb.DS.button
                  :if={@can_manage?}
                  size={:xs}
                  phx-click="unassign_domain"
                  phx-value-domain_id={domain.id}
                  data-confirm={"Remove #{domain.name} from #{@project.name}?"}
                  title="Unassign domain"
                  aria-label={"Unassign #{domain.name}"}
                >
                  <.icon name="hero-x-mark" class="h-4 w-4" />
                </RavnerWeb.DS.button>
                <RavnerWeb.DS.link_button
                  size={:xs}
                  navigate={~p"/domains/#{domain.id}"}
                  aria-label={"Open #{domain.name}"}
                >
                  <.icon name="hero-chevron-right" class="h-4 w-4" />
                </RavnerWeb.DS.link_button>
              </div>
            </div>
          </RavnerWeb.DS.card>
      <% end %>
    </div>
    """
  end

  @doc "Renders the Digital Landscape tab (application grid + Mermaid topology)."
  attr :can_manage?, :boolean, required: true
  attr :mermaid_chart, :string, required: true
  attr :project, :map, required: true

  def landscape_tab(assigns) do
    ~H"""
    <div class="space-y-8">
      <RavnerWeb.DS.section_header
        title="Digital landscape"
        eyebrow="ArchiMate 3.1 (BDAT)"
      >
        <:actions>
          <RavnerWeb.DS.link_button
            :if={@can_manage?}
            navigate={~p"/ownership/applications/new?project_id=#{@project.id}"}
            id="project-add-app-btn"
            size={:sm}
          >
            <.icon name="hero-plus" class="h-3.5 w-3.5" /> Add application
          </RavnerWeb.DS.link_button>
          <RavnerWeb.DS.link_button
            href={~p"/projects/#{@project.id}/export/archimate"}
            download
            id="export-archimate-btn"
            size={:sm}
            title="Open Group ArchiMate 3.1 Exchange XML (Archi, ADOIT and GRC tools)"
          >
            <.icon name="hero-arrow-down-tray" class="h-3.5 w-3.5" /> Export ArchiMate XML
          </RavnerWeb.DS.link_button>
        </:actions>
      </RavnerWeb.DS.section_header>

      <%= if (@project.applications || []) == [] do %>
        <RavnerWeb.DS.empty_block>
          <.icon name="hero-cube-transparent" class="mx-auto mb-4 h-10 w-10 text-(--muted)" />
          <p class="text-sm font-semibold text-(--text-strong)">No applications modelled yet</p>
          <p class="mx-auto mt-1 max-w-md text-xs text-(--muted)">
            Applications are the software workloads (storefronts, APIs, hubs) that tie repositories,
            datastores and domains into one architecture view.
          </p>
          <div :if={@can_manage?} class="mt-4">
            <RavnerWeb.DS.link_button
              navigate={~p"/ownership/applications/new?project_id=#{@project.id}"}
              size={:sm}
            >
              <.icon name="hero-plus" class="h-3.5 w-3.5" /> Add first application
            </RavnerWeb.DS.link_button>
          </div>
        </RavnerWeb.DS.empty_block>
      <% else %>
        <div class="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-3">
          <RavnerWeb.DS.card
            :for={app <- @project.applications}
            class="flex flex-col justify-between p-5"
          >
            <div>
              <div class="mb-3 flex items-start justify-between gap-2">
                <div class="min-w-0">
                  <RavnerWeb.DS.tag>{app.app_type}</RavnerWeb.DS.tag>
                  <h3 class="mt-2 font-display text-lg leading-tight text-(--text-strong)">
                    {app.name}
                  </h3>
                </div>
                <RavnerWeb.DS.status_badge tone={criticality_tone(app.criticality)}>
                  {app.criticality}
                </RavnerWeb.DS.status_badge>
              </div>

              <p :if={app.description} class="mb-4 line-clamp-2 text-xs text-(--muted)">
                {app.description}
              </p>

              <dl class="divide-y divide-(--border) border-t border-(--border) text-xs">
                <div class="flex items-center justify-between gap-3 py-2">
                  <dt class="text-(--muted)">Hosting</dt>
                  <dd class="text-(--text)">
                    {if app.hosting_environment,
                      do: "#{app.hosting_environment.name} (#{app.hosting_environment.provider})",
                      else: "—"}
                  </dd>
                </div>
                <div class="flex items-center justify-between gap-3 py-2">
                  <dt class="text-(--muted)">Datastores</dt>
                  <dd class="font-mono text-(--text)">{length(app.datastores || [])}</dd>
                </div>
                <div class="flex items-center justify-between gap-3 py-2">
                  <dt class="text-(--muted)">Assigned domains</dt>
                  <dd class="font-mono text-(--text)">{length(app.domains || [])}</dd>
                </div>
                <div class="flex items-center justify-between gap-3 py-2">
                  <dt class="text-(--muted)">Policy constraints</dt>
                  <dd class="font-mono text-(--text)">{length(app.constraints || [])}</dd>
                </div>
              </dl>
            </div>

            <div class="mt-4 flex items-center justify-between gap-3 border-t border-(--border) pt-3">
              <span class="text-xs text-(--muted)">Status: {app.lifecycle_state}</span>
              <RavnerWeb.DS.text_link navigate={~p"/ownership/applications/#{app.id}"}>
                Manage app
              </RavnerWeb.DS.text_link>
            </div>
          </RavnerWeb.DS.card>
        </div>

        <RavnerWeb.DS.panel title="Live topology" eyebrow="ArchiMate flowchart (Mermaid)">
          <div
            id="project-landscape-mermaid"
            class="w-full overflow-x-auto rounded-md bg-(--surface-muted) p-4"
            phx-hook=".MermaidRenderer"
            data-chart={@mermaid_chart}
          >
            <div class="mermaid-target flex min-h-[160px] items-center justify-center text-xs text-(--muted)">
              Rendering architecture model...
            </div>
          </div>
        </RavnerWeb.DS.panel>
      <% end %>
    </div>

    <script :type={Phoenix.LiveView.ColocatedHook} name=".MermaidRenderer">
      export default {
        async mounted() {
          await this.renderChart()
        },
        async updated() {
          await this.renderChart()
        },
        async renderChart() {
          const chartCode = this.el.dataset.chart
          const target = this.el.querySelector(".mermaid-target")
          if (!chartCode || !target) return

          try {
            if (!window.mermaid) {
              const script = document.createElement("script")
              script.src = "https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.min.js"
              await new Promise((resolve, reject) => {
                script.onload = resolve
                script.onerror = reject
                document.head.appendChild(script)
              })
              window.mermaid.initialize({
                startOnLoad: false,
                theme: document.documentElement.classList.contains("dark") ? "dark" : "neutral",
                securityLevel: "loose"
              })
            }

            const id = "mermaid-svg-" + Math.random().toString(36).substring(2, 9)
            const { svg } = await window.mermaid.render(id, chartCode)
            target.innerHTML = svg
          } catch (err) {
            console.error("Failed to render Mermaid chart:", err)
            const pre = document.createElement("pre")
            pre.className = "overflow-x-auto whitespace-pre p-4 text-xs text-(--muted)"
            pre.textContent = chartCode
            target.replaceChildren(pre)
          }
        }
      }
    </script>
    """
  end

  defp criticality_tone(c) when c in ["mission_critical", "tier_1"], do: :danger
  defp criticality_tone(_), do: :neutral
end
