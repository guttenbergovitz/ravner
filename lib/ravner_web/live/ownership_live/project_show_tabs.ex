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
    <div class="mb-8">
      <div class="flex items-center justify-between mb-4">
        <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 flex items-center gap-3 dark:text-neutral-200">
          Project Leadership <span class="h-px flex-1 bg-neutral-100 dark:bg-neutral-700"></span>
        </h2>
        <%= if @can_manage? do %>
          <.link
            href={~p"/admin/projects/#{@project.id}/edit"}
            class="text-xs font-light text-neutral-400 hover:text-neutral-900 underline dark:hover:text-neutral-200"
          >
            Change Leadership
          </.link>
        <% end %>
      </div>

      <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
        <%!-- Project Manager (Delivery Lead) --%>
        <div class="border border-neutral-200 bg-white p-5 rounded-none dark:border-neutral-700 dark:bg-neutral-800">
          <div class="flex items-center justify-between mb-3">
            <span class="text-3xs font-mono font-medium uppercase px-2 py-0.5 rounded bg-blue-50 text-blue-700 border border-blue-200 dark:bg-blue-950 dark:text-blue-300 dark:border-blue-800">
              Delivery Lead
            </span>
            <span class="text-xs text-neutral-400">Project Manager</span>
          </div>
          <%= if @project.project_manager do %>
            <.link
              navigate={~p"/ownership/people/#{@project.project_manager.id}"}
              class="flex items-center gap-3 group mt-2"
            >
              <div class="w-10 h-10 rounded-full bg-blue-50 text-blue-700 flex items-center justify-center text-sm font-medium dark:bg-blue-900/40 dark:text-blue-300">
                {String.first(@project.project_manager.first_name)}{String.first(
                  @project.project_manager.last_name
                )}
              </div>
              <div>
                <div class="text-sm font-medium text-neutral-900 group-hover:text-blue-600 dark:text-neutral-100 transition-colors">
                  {@project.project_manager.first_name} {@project.project_manager.last_name}
                </div>
                <div class="text-xs text-neutral-400 flex items-center gap-1.5 mt-0.5">
                  <%= if @project.project_manager.email do %>
                    <span>{@project.project_manager.email}</span>
                  <% end %>
                </div>
              </div>
            </.link>
          <% else %>
            <div class="py-3 text-neutral-400 text-xs italic font-light">
              No Project Manager assigned
            </div>
          <% end %>
        </div>

        <%!-- Product Owner (Client Lead) --%>
        <div class="border border-neutral-200 bg-white p-5 rounded-none dark:border-neutral-700 dark:bg-neutral-800">
          <div class="flex items-center justify-between mb-3">
            <span class="text-3xs font-mono font-medium uppercase px-2 py-0.5 rounded bg-amber-50 text-amber-700 border border-amber-200 dark:bg-amber-950 dark:text-amber-300 dark:border-amber-800">
              Client Lead
            </span>
            <span class="text-xs text-neutral-400">Product Owner</span>
          </div>
          <%= if @project.product_owner do %>
            <.link
              navigate={~p"/ownership/people/#{@project.product_owner.id}"}
              class="flex items-center gap-3 group mt-2"
            >
              <div class="w-10 h-10 rounded-full bg-amber-50 text-amber-700 flex items-center justify-center text-sm font-medium dark:bg-amber-900/40 dark:text-amber-300">
                {String.first(@project.product_owner.first_name)}{String.first(
                  @project.product_owner.last_name
                )}
              </div>
              <div>
                <div class="text-sm font-medium text-neutral-900 group-hover:text-amber-600 dark:text-neutral-100 transition-colors">
                  {@project.product_owner.first_name} {@project.product_owner.last_name}
                </div>
                <div class="text-xs text-neutral-400 flex items-center gap-1.5 mt-0.5">
                  <%= if @project.product_owner.email do %>
                    <span>{@project.product_owner.email}</span>
                  <% end %>
                </div>
              </div>
            </.link>
          <% else %>
            <div class="py-3 text-neutral-400 text-xs italic font-light">
              No Product Owner assigned
            </div>
          <% end %>
        </div>
      </div>
    </div>

    <div class="flex items-center justify-between mb-4">
      <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 flex items-center gap-3 dark:text-neutral-200">
        Technical Team Roster <span class="h-px flex-1 bg-neutral-100 dark:bg-neutral-700"></span>
      </h2>
      <%= if @can_manage? do %>
        <.link
          href={~p"/admin/projects/#{@project.id}/edit"}
          class="text-xs font-light text-neutral-400 hover:text-neutral-900 underline dark:hover:text-neutral-200"
        >
          Manage Roster
        </.link>
      <% end %>
    </div>

    <%= if @team == [] do %>
      <%= if @search_query != "" do %>
        <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
          <div class="text-sm font-light text-neutral-400 mb-4">
            No team members matching "{@search_query}".
          </div>
          <button
            phx-click="search"
            phx-value-query=""
            class="text-xs font-normal text-neutral-600 hover:text-neutral-900 underline"
          >
            Clear search
          </button>
        </div>
      <% else %>
        <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
          <.icon name="hero-users" class="w-10 h-10 text-neutral-200 mx-auto mb-4" />
          <h3 class="text-sm font-light text-neutral-500 mb-2">
            No technical team members yet
          </h3>
          <p class="text-xs font-light text-neutral-400 max-w-md mx-auto mb-4 leading-relaxed">
            Assign technical specialists — Developers, QA, DevOps, Security, Designers — to the project roster.
          </p>
          <.link
            href={~p"/admin/projects/#{@project.id}/edit"}
            class="text-xs font-normal text-neutral-600 hover:text-neutral-900 underline"
          >
            Manage roster
          </.link>
        </div>
      <% end %>
    <% else %>
      <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700">
        <%= for member <- @team do %>
          <.link
            navigate={~p"/ownership/people/#{member.person_id}"}
            class="flex items-center justify-between p-4 hover:bg-neutral-50 transition-colors group dark:hover:bg-neutral-700"
          >
            <div class="flex items-center gap-4">
              <div class="w-10 h-10 rounded-full bg-neutral-100 flex items-center justify-center text-sm font-light text-neutral-500 dark:bg-neutral-700 dark:text-neutral-400">
                {String.first(member.first_name)}{String.first(member.last_name)}
              </div>
              <div>
                <div class="text-sm font-normal text-neutral-900">
                  {member.first_name} {member.last_name}
                </div>
                <div class="text-xs font-light text-neutral-400 flex items-center gap-2">
                  <%= if member.title do %>
                    <span>{member.title}</span>
                    <span class="text-neutral-300">|</span>
                  <% end %>
                  <%= if member.email do %>
                    <span>{member.email}</span>
                  <% end %>
                </div>
              </div>
            </div>
            <div class="flex items-center gap-4">
              <span class="text-3xs uppercase tracking-widest text-neutral-600 bg-neutral-100 px-2 py-1">
                {member.role}
              </span>
              <.icon
                name="hero-chevron-right"
                class="w-4 h-4 text-neutral-300 group-hover:text-neutral-500 transition-colors"
              />
            </div>
          </.link>
        <% end %>
      </div>
    <% end %>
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
      <div class="flex items-center justify-between">
        <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 flex items-center gap-3 dark:text-neutral-200">
          Linked Repositories <span class="h-px flex-1 bg-neutral-100 dark:bg-neutral-700"></span>
        </h2>
        <div class="flex items-center gap-2">
          <%= if @repositories != [] and @can_manage? do %>
            <.link
              href={~p"/admin/projects/#{@project.id}/sbom.cdx.json"}
              id="btn-export-project-sbom"
              title="Export Aggregated CycloneDX 1.5 SBOM for all project repositories"
              class="btn-line text-2xs py-1 px-2.5 inline-flex items-center gap-1.5 text-neutral-600 hover:text-neutral-900 dark:text-neutral-300 dark:hover:text-white"
            >
              <.icon name="hero-arrow-down-tray" class="w-3.5 h-3.5" /> Export SBOM
            </.link>
          <% end %>
          <%= if @can_manage? do %>
            <button
              type="button"
              phx-click="open_link_repo"
              id="open-link-repo-btn"
              class="btn-line text-2xs py-1 px-2.5 inline-flex items-center gap-1.5"
            >
              <.icon name="hero-plus" class="w-3.5 h-3.5" /> Link Repository
            </button>
          <% end %>
        </div>
      </div>

      <%= if @repositories == [] do %>
        <%= if @search_query != "" do %>
          <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <div class="text-sm font-light text-neutral-400 mb-4">
              No repositories matching "{@search_query}".
            </div>
            <button
              phx-click="search"
              phx-value-query=""
              class="text-xs font-normal text-neutral-600 hover:text-neutral-900 underline"
            >
              Clear search
            </button>
          </div>
        <% else %>
          <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <.icon name="hero-code-bracket" class="w-10 h-10 text-neutral-200 mx-auto mb-4" />
            <h3 class="text-sm font-light text-neutral-500 mb-2">No repositories linked</h3>
            <p class="text-xs font-light text-neutral-400 max-w-md mx-auto mb-4 leading-relaxed">
              Link your code repositories — Bitbucket, GitHub, GitLab — to this project
              to monitor commits, tech stack, and asset synchronization in real time.
            </p>
            <%= if @can_manage? do %>
              <button
                type="button"
                phx-click="open_link_repo"
                id="empty-link-repo-btn"
                class="btn-line text-xs py-1.5 px-3 inline-flex items-center gap-1.5"
              >
                <.icon name="hero-plus" class="w-3.5 h-3.5" /> Link your first repository
              </button>
            <% end %>
          </div>
        <% end %>
      <% else %>
        <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700">
          <%= for repo <- @repositories do %>
            <div
              class="p-4 sm:p-5 hover:bg-neutral-50/50 transition-colors dark:hover:bg-neutral-800/50"
              id={"repo-card-#{repo.id}"}
            >
              <div class="flex items-start justify-between gap-4">
                <div class="flex items-start gap-3.5 min-w-0 flex-1">
                  <div class="w-9 h-9 rounded bg-neutral-100 flex items-center justify-center shrink-0 dark:bg-neutral-700">
                    <%= case repo.provider do %>
                      <% "bitbucket" -> %>
                        <.icon
                          name="hero-code-bracket-square"
                          class="w-5 h-5 text-blue-600 dark:text-blue-400"
                        />
                      <% "github" -> %>
                        <.icon
                          name="hero-code-bracket-square"
                          class="w-5 h-5 text-neutral-900 dark:text-neutral-100"
                        />
                      <% "gitlab" -> %>
                        <.icon
                          name="hero-code-bracket-square"
                          class="w-5 h-5 text-orange-600 dark:text-orange-400"
                        />
                      <% _ -> %>
                        <.icon name="hero-code-bracket" class="w-5 h-5 text-neutral-400" />
                    <% end %>
                  </div>

                  <div class="min-w-0 flex-1">
                    <div class="flex items-center gap-2.5 flex-wrap">
                      <a
                        href={repo.url}
                        target="_blank"
                        rel="noopener noreferrer"
                        class="text-sm font-medium text-neutral-900 hover:text-blue-600 dark:text-neutral-100 dark:hover:text-blue-400 transition-colors inline-flex items-center gap-1"
                      >
                        {repo.external_id || repo.url}
                        <.icon
                          name="hero-arrow-top-right-on-square"
                          class="w-3.5 h-3.5 opacity-60"
                        />
                      </a>

                      <span class={[
                        "text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono",
                        case repo.provider do
                          "bitbucket" ->
                            "bg-blue-50 text-blue-700 border-blue-200 dark:bg-blue-950 dark:text-blue-300 dark:border-blue-800"

                          "github" ->
                            "bg-neutral-100 text-neutral-800 border-neutral-300 dark:bg-neutral-800 dark:text-neutral-200 dark:border-neutral-700"

                          "gitlab" ->
                            "bg-orange-50 text-orange-700 border-orange-200 dark:bg-orange-950 dark:text-orange-300 dark:border-orange-800"

                          _ ->
                            "bg-neutral-50 text-neutral-600 border-neutral-200 dark:bg-neutral-800 dark:text-neutral-400 dark:border-neutral-700"
                        end
                      ]}>
                        {repo.provider || "git"}
                      </span>

                      <span class="text-4xs uppercase tracking-widest text-neutral-500 border border-neutral-200 px-1.5 py-0.5 dark:text-neutral-400 dark:border-neutral-700">
                        {repo.kind}
                      </span>

                      <%= if @can_manage? do %>
                        <form
                          id={"repo-owner-form-#{repo.id}"}
                          phx-change="set_repo_technical_owner"
                          class="inline-flex items-center gap-1"
                        >
                          <input type="hidden" name="repo_id" value={repo.id} />
                          <.icon
                            name="hero-wrench-screwdriver"
                            class="w-3 h-3 text-neutral-400 shrink-0"
                          />
                          <select
                            name="technical_owner_id"
                            id={"repo-owner-select-#{repo.id}"}
                            class="text-3xs py-0.5 pl-1.5 pr-5 border border-neutral-200 dark:border-neutral-700 rounded bg-white dark:bg-neutral-900 text-neutral-600 dark:text-neutral-300"
                            title="Assign Technical Owner / Maintainer"
                          >
                            <option value="">No tech owner</option>
                            <%= for person <- @people do %>
                              <option
                                value={person.id}
                                selected={repo.technical_owner_id == person.id}
                              >
                                {person.first_name} {person.last_name}
                              </option>
                            <% end %>
                          </select>
                        </form>
                      <% else %>
                        <%= if match?(%Ravner.Inventory.Person{}, repo.technical_owner) do %>
                          <.link
                            navigate={~p"/ownership/people/#{repo.technical_owner.id}"}
                            class="text-4xs px-1.5 py-0.5 rounded border border-neutral-200 dark:border-neutral-700 text-neutral-600 dark:text-neutral-300 inline-flex items-center gap-1 hover:underline"
                          >
                            <.icon name="hero-wrench-screwdriver" class="w-3 h-3 text-neutral-400" />
                            <span>
                              {repo.technical_owner.first_name} {repo.technical_owner.last_name}
                            </span>
                          </.link>
                        <% end %>
                      <% end %>

                      <%= if repo.domain_id && match?(%Ravner.Domains.Domain{}, repo.domain) do %>
                        <.link
                          navigate={~p"/domains/#{repo.domain.id}"}
                          class={[
                            "text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border inline-flex items-center gap-1 transition-colors",
                            if(repo.is_primary,
                              do:
                                "bg-emerald-50 text-emerald-700 border-emerald-200 hover:bg-emerald-100 dark:bg-emerald-950 dark:text-emerald-300 dark:border-emerald-800",
                              else:
                                "bg-cyan-50 text-cyan-700 border-cyan-200 hover:bg-cyan-100 dark:bg-cyan-950 dark:text-cyan-300 dark:border-cyan-800"
                            )
                          ]}
                          title={
                            if repo.is_primary,
                              do: "Primary repository for domain #{repo.domain.name}",
                              else: "Attached to domain #{repo.domain.name}"
                          }
                        >
                          <.icon name="hero-globe-alt" class="w-3 h-3" />
                          <span>{repo.domain.name}</span>
                          <%= if repo.is_primary do %>
                            <span class="font-semibold text-4xs tracking-tight">
                              (Primary)
                            </span>
                          <% end %>
                        </.link>
                      <% else %>
                        <span
                          class="text-4xs uppercase tracking-wider text-neutral-600 bg-neutral-100 border border-neutral-200 px-1.5 py-0.5 rounded dark:bg-neutral-800 dark:text-neutral-400 dark:border-neutral-700 inline-flex items-center gap-1"
                          title="Direct project repository (shared across project domains)"
                        >
                          <.icon name="hero-folder" class="w-3 h-3 text-neutral-400" />
                          <span>Project-wide</span>
                        </span>
                      <% end %>

                      <%!-- Security / SCA status badge --%>
                      <%= case repo.scan_status do %>
                        <% "clean" -> %>
                          <span
                            class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950 dark:text-emerald-300 dark:border-emerald-800 inline-flex items-center gap-1"
                            title="0 known dependencies vulnerabilities discovered"
                          >
                            <.icon name="hero-shield-check" class="w-3 h-3 text-emerald-600" /> Clean
                          </span>
                        <% "vulnerable" -> %>
                          <button
                            type="button"
                            phx-click="view_repo_vulnerabilities"
                            phx-value-id={repo.id}
                            class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-red-50 text-red-700 border-red-200 dark:bg-red-950 dark:text-red-300 dark:border-red-800 hover:bg-red-100 dark:hover:bg-red-900 inline-flex items-center gap-1 transition-colors"
                            title={"#{repo.vulnerability_count} vulnerabilities detected. Click to view details."}
                          >
                            <.icon
                              name="hero-shield-exclamation"
                              class="w-3 h-3 text-red-600"
                            />
                            <span>{repo.vulnerability_count} CVEs</span>
                            <%= if repo.critical_vuln_count > 0 do %>
                              <span class="font-bold text-4xs">
                                ({repo.critical_vuln_count} crit)
                              </span>
                            <% end %>
                          </button>
                        <% "scanning" -> %>
                          <span class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-amber-50 text-amber-700 border-amber-200 dark:bg-amber-950 dark:text-amber-300 dark:border-amber-800 inline-flex items-center gap-1 animate-pulse">
                            <.icon
                              name="hero-arrow-path"
                              class="w-3 h-3 animate-spin text-amber-600"
                            /> Scanning...
                          </span>
                        <% _ -> %>
                          <span
                            class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-neutral-100 text-neutral-500 border-neutral-200 dark:bg-neutral-800 dark:text-neutral-400 dark:border-neutral-700 inline-flex items-center gap-1 opacity-70"
                            title="Dependencies not yet scanned for CVEs"
                          >
                            <.icon
                              name="hero-shield-exclamation"
                              class="w-3 h-3 text-neutral-400"
                            /> Unscanned
                          </span>
                      <% end %>

                      <%= if (repo.secrets_count || 0) > 0 do %>
                        <span
                          class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-amber-50 text-amber-800 border-amber-300 dark:bg-amber-950 dark:text-amber-300 dark:border-amber-800 inline-flex items-center gap-1"
                          title={"#{repo.secrets_count} exposed credentials detected"}
                        >
                          <.icon name="hero-key" class="w-3 h-3 text-amber-600" />
                          <span>{repo.secrets_count} Secrets</span>
                        </span>
                      <% end %>
                    </div>

                    <%!-- Live commit pulse --%>
                    <%= if repo.last_commit_hash do %>
                      <div class="mt-2 flex items-center gap-2 text-xs text-neutral-600 dark:text-neutral-300 flex-wrap">
                        <span class="font-mono text-3xs bg-neutral-100 dark:bg-neutral-700 px-1.5 py-0.2 rounded border border-neutral-200 dark:border-neutral-600">
                          {String.slice(repo.last_commit_hash, 0, 7)}
                        </span>
                        <span class="font-normal text-neutral-900 dark:text-neutral-100 truncate max-w-sm sm:max-w-md">
                          {repo.last_commit_message}
                        </span>
                        <span class="text-neutral-400 text-2xs flex items-center gap-1">
                          by {repo.last_commit_author || "committer"}
                          <%= if repo.last_commit_at do %>
                            <span>• {format_relative_timestamp(repo.last_commit_at)}</span>
                          <% end %>
                        </span>
                      </div>
                    <% else %>
                      <div class="mt-1.5 text-xs text-neutral-400 italic flex items-center gap-1">
                        <.icon name="hero-clock" class="w-3 h-3" />
                        <span>No commit history synced yet</span>
                      </div>
                    <% end %>

                    <%!-- Tech Stack Chips --%>
                    <%= if repo.technology || repo.main_language do %>
                      <div class="mt-2.5 flex items-center gap-1.5 flex-wrap">
                        <span class="text-4xs uppercase tracking-wider text-neutral-400 font-medium mr-1">
                          Tech:
                        </span>
                        <%= for tech <- String.split(repo.technology || repo.main_language || "", ",", trim: true) do %>
                          <span class="text-3xs px-2 py-0.5 rounded border border-neutral-200 bg-neutral-50 text-neutral-700 dark:border-neutral-700 dark:bg-neutral-800 dark:text-neutral-300 font-mono">
                            {String.trim(tech)}
                          </span>
                        <% end %>
                      </div>
                    <% end %>

                    <%= if repo.notes do %>
                      <p class="text-xs font-light text-neutral-400 mt-1.5 line-clamp-2">
                        {repo.notes}
                      </p>
                    <% end %>
                  </div>
                </div>

                <%!-- Actions --%>
                <div class="flex items-center gap-1 shrink-0">
                  <%= if @can_manage? do %>
                    <button
                      type="button"
                      phx-click="scan_repo"
                      phx-value-id={repo.id}
                      id={"scan-repo-#{repo.id}"}
                      class="p-1.5 text-emerald-600 hover:text-emerald-800 dark:text-emerald-400 dark:hover:text-emerald-200 transition-colors"
                      title="Scan dependencies for CVEs via OSV.dev"
                    >
                      <.icon name="hero-shield-check" class="w-4 h-4" />
                    </button>
                    <button
                      type="button"
                      phx-click="sync_repo"
                      phx-value-id={repo.id}
                      class="p-1.5 text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-200 transition-colors"
                      title="Sync commits and tech stack"
                    >
                      <.icon name="hero-arrow-path" class="w-4 h-4" />
                    </button>
                    <.link
                      href={~p"/admin/repositories/#{repo.id}/sbom.cdx.json"}
                      id={"export-sbom-repo-#{repo.id}"}
                      class="p-1.5 text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-200 transition-colors"
                      title="Download CycloneDX 1.5 SBOM"
                    >
                      <.icon name="hero-arrow-down-tray" class="w-4 h-4" />
                    </.link>
                    <button
                      type="button"
                      phx-click="unlink_repo"
                      phx-value-id={repo.id}
                      data-confirm="Are you sure you want to unlink this repository from the project?"
                      class="p-1.5 text-neutral-400 hover:text-red-600 transition-colors"
                      title="Unlink repository"
                    >
                      <.icon name="hero-trash" class="w-4 h-4" />
                    </button>
                  <% end %>
                </div>
              </div>
            </div>
          <% end %>
        </div>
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
      <div class="flex items-center justify-between">
        <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 flex items-center gap-3 dark:text-neutral-200">
          Assigned Domains <span class="h-px flex-1 bg-neutral-100 dark:bg-neutral-700"></span>
        </h2>
        <%= if @can_manage? do %>
          <button
            type="button"
            phx-click="open_assign_domain"
            id="open-assign-domain-btn"
            class="btn-line text-2xs py-1 px-2.5 inline-flex items-center gap-1.5"
          >
            <.icon name="hero-plus" class="w-3.5 h-3.5" /> Assign Domain
          </button>
        <% end %>
      </div>

      <%= if @domains == [] do %>
        <%= if @search_query != "" do %>
          <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <div class="text-sm font-light text-neutral-400">
              No domains matching "{@search_query}".
            </div>
            <button
              phx-click="search"
              phx-value-query=""
              class="text-xs font-normal text-neutral-600 hover:text-neutral-900 underline"
            >
              Clear search
            </button>
          </div>
        <% else %>
          <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
            <.icon name="hero-globe-alt" class="w-10 h-10 text-neutral-200 mx-auto mb-4" />
            <h3 class="text-sm font-light text-neutral-500 mb-2">No domains assigned</h3>
            <p class="text-xs font-light text-neutral-400 max-w-md mx-auto leading-relaxed">
              Domains linked to this project will inherit governance policies and leadership roles (PM &amp; PO).
            </p>
            <%= if @can_manage? do %>
              <button
                type="button"
                phx-click="open_assign_domain"
                class="mt-4 btn-line text-xs py-1.5 px-3 inline-flex items-center gap-1.5"
              >
                <.icon name="hero-plus" class="w-3.5 h-3.5" /> Assign Domain
              </button>
            <% end %>
          </div>
        <% end %>
      <% else %>
        <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700">
          <%= for domain <- @domains do %>
            <div class="flex items-center justify-between p-4 hover:bg-neutral-50 transition-colors group dark:hover:bg-neutral-700">
              <div class="flex-1 min-w-0 pr-4">
                <.link
                  navigate={~p"/domains/#{domain.id}"}
                  class="text-sm font-medium text-neutral-900 hover:underline dark:text-neutral-100"
                >
                  {domain.name}
                </.link>
                <div class="flex items-center gap-2 mt-1 text-2xs text-neutral-500 dark:text-neutral-400">
                  <%= if not domain.has_custom_contacts? do %>
                    <span class="inline-flex items-center gap-1 text-3xs text-emerald-700 bg-emerald-50 dark:bg-emerald-950/40 dark:text-emerald-300 px-1.5 py-0.5 border border-emerald-200 dark:border-emerald-800 font-medium">
                      <.icon name="hero-shield-check" class="w-3 h-3" /> Inherits PM/PO
                    </span>
                  <% else %>
                    <span class="inline-flex items-center gap-1 text-3xs text-neutral-600 bg-neutral-100 dark:bg-neutral-700 dark:text-neutral-300 px-1.5 py-0.5">
                      Custom Contacts
                    </span>
                  <% end %>
                  <%= if domain.lifecycle_state do %>
                    <span class="text-4xs uppercase tracking-widest text-neutral-500 border border-neutral-200 px-1.5 py-0.5 dark:text-neutral-400 dark:border-neutral-700">
                      {domain.lifecycle_state}
                    </span>
                  <% end %>
                </div>
              </div>
              <div class="flex items-center gap-3">
                <%= if @can_manage? do %>
                  <button
                    type="button"
                    phx-click="unassign_domain"
                    phx-value-domain_id={domain.id}
                    data-confirm={"Are you sure you want to remove #{domain.name} from #{@project.name}?"}
                    class="text-neutral-400 hover:text-red-600 dark:hover:text-red-400 p-1 transition-colors"
                    title="Unassign Domain"
                  >
                    <.icon name="hero-x-mark" class="w-4 h-4" />
                  </button>
                <% end %>
                <.link
                  navigate={~p"/domains/#{domain.id}"}
                  class="text-neutral-300 hover:text-neutral-600 dark:hover:text-neutral-300"
                >
                  <.icon name="hero-chevron-right" class="w-4 h-4" />
                </.link>
              </div>
            </div>
          <% end %>
        </div>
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
      <%!-- Landscape Header & Export Toolbar --%>
      <div class="flex items-center justify-between border-b border-neutral-100 pb-4 dark:border-neutral-800">
        <div>
          <h2 class="text-xs font-normal uppercase tracking-widest text-neutral-800 flex items-center gap-3 dark:text-neutral-200">
            Digital Landscape Architecture (BDAT Metamodel)
          </h2>
          <p class="text-xs font-light text-neutral-400 mt-1">
            ArchiMate 3.1 view connecting Applications, Datastores, Ingress Boundaries, and Compliance Constraints.
          </p>
        </div>
        <div class="flex items-center gap-3">
          <%= if @can_manage? do %>
            <.link
              navigate={~p"/ownership/applications/new?project_id=#{@project.id}"}
              id="project-add-app-btn"
              class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5 text-emerald-600 border-emerald-200 hover:bg-emerald-50 dark:border-emerald-800 dark:hover:bg-emerald-950/40 transition-colors"
            >
              <.icon name="hero-plus" class="w-3.5 h-3.5" />
              <span>Add Application</span>
            </.link>
          <% end %>
          <a
            href={~p"/projects/#{@project.id}/export/archimate"}
            download
            id="export-archimate-btn"
            class="btn-line text-2xs py-1 px-3 inline-flex items-center gap-1.5 hover:bg-neutral-100 dark:hover:bg-neutral-800 transition-colors"
            title="Download standard Open Group ArchiMate 3.1 Exchange XML (compatible with ADOIT, Archi, and enterprise GRC tools)"
          >
            <.icon name="hero-arrow-down-tray" class="w-3.5 h-3.5 text-neutral-500" />
            <span>Export ADOIT / ArchiMate XML</span>
          </a>
        </div>
      </div>

      <%!-- Applications Grid --%>
      <%= if (@project.applications || []) == [] do %>
        <div class="py-16 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50">
          <.icon name="hero-cube-transparent" class="w-10 h-10 text-neutral-300 mx-auto mb-4" />
          <h3 class="text-sm font-light text-neutral-500 mb-2">
            No Applications Modeled Yet
          </h3>
          <p class="text-xs font-light text-neutral-400 max-w-md mx-auto leading-relaxed mb-6">
            Applications represent functional software workloads (storefronts, APIs, hubs) that bind repositories, datastores, and domains under continuous architecture governance.
          </p>
          <%= if @can_manage? do %>
            <.link
              navigate={~p"/ownership/applications/new?project_id=#{@project.id}"}
              class="btn-line text-xs py-2 px-4 inline-flex items-center gap-2"
            >
              <.icon name="hero-plus" class="w-4 h-4" /> Add First Application
            </.link>
          <% end %>
        </div>
      <% else %>
        <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
          <%= for app <- @project.applications do %>
            <div class="border border-neutral-200 bg-white p-5 dark:border-neutral-700 dark:bg-neutral-800 flex flex-col justify-between">
              <div>
                <div class="flex items-start justify-between gap-2 mb-3">
                  <div>
                    <span class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-amber-50 text-amber-700 border-amber-200 dark:bg-amber-950 dark:text-amber-300 dark:border-amber-800">
                      {app.app_type}
                    </span>
                    <h4 class="text-base font-light text-neutral-900 mt-2 dark:text-neutral-100">
                      {app.name}
                    </h4>
                  </div>
                  <span class={[
                    "text-4xs uppercase font-mono px-1.5 py-0.5 border rounded",
                    if(app.criticality == "mission_critical" or app.criticality == "tier_1",
                      do:
                        "bg-red-50 text-red-700 border-red-200 dark:bg-red-950 dark:text-red-300 dark:border-red-800",
                      else:
                        "bg-neutral-50 text-neutral-600 border-neutral-200 dark:bg-neutral-900 dark:text-neutral-300 dark:border-neutral-700"
                    )
                  ]}>
                    {app.criticality}
                  </span>
                </div>

                <%= if app.description do %>
                  <p class="text-xs font-light text-neutral-500 mb-4 line-clamp-2">
                    {app.description}
                  </p>
                <% end %>

                <div class="space-y-2 text-xs border-t border-neutral-100 pt-3 dark:border-neutral-700/60">
                  <div class="flex items-center justify-between text-neutral-500">
                    <span class="text-3xs uppercase font-mono text-neutral-400">
                      Hosting
                    </span>
                    <span class="font-light text-neutral-700 dark:text-neutral-300">
                      {if app.hosting_environment,
                        do: "#{app.hosting_environment.name} (#{app.hosting_environment.provider})",
                        else: "—"}
                    </span>
                  </div>
                  <div class="flex items-center justify-between text-neutral-500">
                    <span class="text-3xs uppercase font-mono text-neutral-400">
                      Datastores
                    </span>
                    <span class="font-mono text-neutral-700 dark:text-neutral-300">
                      {length(app.datastores || [])}
                    </span>
                  </div>
                  <div class="flex items-center justify-between text-neutral-500">
                    <span class="text-3xs uppercase font-mono text-neutral-400">
                      Assigned Domains
                    </span>
                    <span class="font-mono text-neutral-700 dark:text-neutral-300">
                      {length(app.domains || [])}
                    </span>
                  </div>
                  <div class="flex items-center justify-between text-neutral-500">
                    <span class="text-3xs uppercase font-mono text-neutral-400">
                      Policy Constraints
                    </span>
                    <span class="font-mono text-neutral-700 dark:text-neutral-300">
                      {length(app.constraints || [])}
                    </span>
                  </div>
                </div>
              </div>

              <div class="mt-4 pt-3 border-t border-neutral-100 dark:border-neutral-700/60 flex items-center justify-between">
                <span class="text-3xs uppercase font-mono text-neutral-400">
                  Status: {app.lifecycle_state}
                </span>
                <.link
                  navigate={~p"/ownership/applications/#{app.id}"}
                  class="text-xs text-neutral-600 hover:text-neutral-900 dark:text-neutral-300 dark:hover:text-white inline-flex items-center gap-1 font-medium group"
                >
                  Manage App
                  <.icon
                    name="hero-arrow-right"
                    class="w-3.5 h-3.5 group-hover:translate-x-0.5 transition-transform"
                  />
                </.link>
              </div>
            </div>
          <% end %>
        </div>

        <%!-- Mermaid UML-like Architecture Topology --%>
        <div class="border border-neutral-200 bg-white p-6 dark:border-neutral-700 dark:bg-neutral-800">
          <div class="flex items-center justify-between mb-4 border-b border-neutral-100 pb-3 dark:border-neutral-700">
            <h3 class="text-xs font-normal uppercase tracking-widest text-neutral-800 dark:text-neutral-200 flex items-center gap-2">
              <.icon name="hero-chart-bar-square" class="w-4 h-4 text-neutral-400" />
              Live Topology &amp; Line of Sight Diagram
            </h3>
            <span class="text-3xs font-mono text-neutral-400 uppercase">
              ArchiMate Flowchart (Mermaid)
            </span>
          </div>

          <div
            id="project-landscape-mermaid"
            class="w-full overflow-x-auto p-4 bg-neutral-50 dark:bg-neutral-900/60 rounded border border-neutral-100 dark:border-neutral-800"
            phx-hook=".MermaidRenderer"
            data-chart={@mermaid_chart}
          >
            <div class="mermaid-target flex justify-center min-h-[160px] items-center text-xs font-mono text-neutral-400">
              Rendering architecture model...
            </div>
          </div>
        </div>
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
            target.innerHTML = '<pre class="text-xs text-neutral-500 font-mono p-4 overflow-x-auto whitespace-pre">' + chartCode + '</pre>'
          }
        }
      }
    </script>
    """
  end
end
