defmodule RavnerWeb.Components.RepositoryModals do
  @moduledoc """
  Synergy modal components shared by `RavnerWeb.AdminLive.Repositories` and
  `RavnerWeb.OwnershipLive.ProjectShow`:
  - `vulns_modal/1`
  - `secrets_modal/1`
  - `link_repo_modal/1`
  """

  use RavnerWeb, :html

  @link_repo_subtitle """
  Connect a code repository to monitor commit activity, tech stack, and dependency CVEs.
  """

  @doc "Renders the repository dependency vulnerabilities inspection modal."
  attr :viewing_vulns, :map, default: nil

  def vulns_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@viewing_vulns}
      id="vulns-modal"
      dialog_id="vulns-dialog"
      show={true}
      title={@viewing_vulns.repository.external_id || @viewing_vulns.repository.url}
      subtitle={
        "Scanned: " <>
          if(@viewing_vulns.repository.last_scanned_at,
            do: Calendar.strftime(@viewing_vulns.repository.last_scanned_at, "%Y-%m-%d %H:%M UTC"),
            else: "Never"
          )
      }
      on_close="close_vulns"
      size={:xl}
    >
      <div class="flex items-center justify-between gap-2 mb-4 pb-3 border-b border-neutral-100 dark:border-neutral-800">
        <.synergy_badge tone={:danger} size={:sm}>
          {length(@viewing_vulns.vulnerabilities)} Vulnerabilities
        </.synergy_badge>
        <.link
          href={~p"/admin/repositories/#{@viewing_vulns.repository.id}/sbom.cdx.json"}
          id={"btn-modal-sbom-#{@viewing_vulns.repository.id}"}
          class="text-xs uppercase tracking-widest text-neutral-700 dark:text-neutral-300 border border-neutral-300 dark:border-neutral-700 px-2.5 py-1 hover:border-neutral-900 dark:hover:border-neutral-100 flex items-center gap-1.5 transition-colors"
          title="Download CycloneDX 1.5 SBOM (JSON)"
        >
          <.icon name="hero-arrow-down-tray" class="w-3.5 h-3.5" /> Export SBOM
        </.link>
      </div>

      <div class="space-y-3">
        <%= if @viewing_vulns.vulnerabilities == [] do %>
          <.synergy_empty_state
            icon="hero-check-circle"
            title="No dependencies vulnerabilities detected in this repository."
          />
        <% else %>
          <%= for v <- @viewing_vulns.vulnerabilities do %>
            <div class="p-4 border border-neutral-200 dark:border-neutral-700 rounded-sm bg-neutral-50/50 dark:bg-neutral-800/40 space-y-2">
              <div class="flex items-center justify-between gap-2">
                <div class="flex items-center gap-2">
                  <.synergy_badge tone={severity_tone(v.severity)}>
                    {v.severity || "UNKNOWN"}
                  </.synergy_badge>
                  <span class="font-mono text-xs font-semibold text-neutral-900 dark:text-neutral-100">
                    {v.package_name} {if v.installed_version, do: "@ #{v.installed_version}"}
                  </span>
                </div>
                <.synergy_kbd :if={v.advisory_id}>{v.advisory_id}</.synergy_kbd>
              </div>

              <p :if={v.title} class="text-xs font-medium text-neutral-800 dark:text-neutral-200">
                {v.title}
              </p>

              <p
                :if={v.description}
                class="text-2xs text-neutral-500 dark:text-neutral-400 leading-relaxed"
              >
                {v.description}
              </p>

              <div class="pt-2 border-t border-neutral-200/60 dark:border-neutral-700/60 flex items-center justify-between text-3xs text-neutral-500">
                <span>
                  Ecosystem: <strong class="font-mono">{v.ecosystem || "Generic"}</strong>
                </span>
                <%= if v.fixed_version do %>
                  <span class="text-emerald-600 dark:text-emerald-400 font-mono">
                    Fix available: upgrade to &gt;= {v.fixed_version}
                  </span>
                <% else %>
                  <span class="text-neutral-400">No fix version published</span>
                <% end %>
              </div>
            </div>
          <% end %>
        <% end %>
      </div>
    </.synergy_modal>
    """
  end

  @doc "Renders the repository secrets findings inspection modal."
  attr :viewing_secrets, :map, default: nil

  def secrets_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@viewing_secrets}
      id="secrets-modal"
      dialog_id="secrets-dialog"
      show={true}
      title={@viewing_secrets.repository.external_id || @viewing_secrets.repository.url}
      subtitle="In-process pattern matching & Shannon entropy detection"
      on_close="close_secrets"
      size={:xl}
    >
      <div class="mb-4 pb-3 border-b border-neutral-100 dark:border-neutral-800">
        <.synergy_badge
          tone={if(length(@viewing_secrets.secrets) > 0, do: :danger, else: :success)}
          size={:sm}
        >
          {length(@viewing_secrets.secrets)} Discovered Secrets
        </.synergy_badge>
      </div>

      <div class="space-y-3">
        <%= if @viewing_secrets.secrets == [] do %>
          <.synergy_empty_state
            icon="hero-check-circle"
            title="No exposed secrets or credentials detected in repository configuration files."
          />
        <% else %>
          <%= for s <- @viewing_secrets.secrets do %>
            <div
              class="p-4 rounded-sm border border-neutral-200 bg-neutral-50/50 dark:border-neutral-800 dark:bg-neutral-800/40 flex flex-col sm:flex-row sm:items-center justify-between gap-4"
              id={"secret-finding-#{s.id}"}
            >
              <div class="space-y-1.5 flex-1 min-w-0">
                <div class="flex items-center gap-2 flex-wrap">
                  <span class="text-xs font-semibold text-neutral-900 dark:text-neutral-100">
                    {s.rule_name}
                  </span>
                  <.synergy_badge tone={severity_tone(s.severity)}>{s.severity}</.synergy_badge>
                  <.synergy_badge tone={secret_status_tone(s.status)}>{s.status}</.synergy_badge>
                </div>

                <div class="text-xs font-mono text-neutral-600 dark:text-neutral-400 truncate">
                  <span>{s.file_path}:{s.line_number}</span>
                </div>

                <div class="mt-1">
                  <.synergy_kbd>{s.masked_value}</.synergy_kbd>
                </div>
              </div>

              <div class="flex items-center gap-2 shrink-0">
                <%= if s.status == "active" do %>
                  <.synergy_button
                    variant={:line}
                    size={:xs}
                    phx-click="mark_secret_status"
                    phx-value-id={s.id}
                    phx-value-status="false_positive"
                    id={"btn-fp-secret-#{s.id}"}
                  >
                    False Positive
                  </.synergy_button>
                  <.synergy_button
                    variant={:filled}
                    size={:xs}
                    phx-click="mark_secret_status"
                    phx-value-id={s.id}
                    phx-value-status="resolved"
                    id={"btn-resolve-secret-#{s.id}"}
                  >
                    Resolve
                  </.synergy_button>
                <% else %>
                  <.synergy_button
                    variant={:line}
                    size={:xs}
                    phx-click="mark_secret_status"
                    phx-value-id={s.id}
                    phx-value-status="active"
                    id={"btn-reactivate-secret-#{s.id}"}
                  >
                    Reactivate
                  </.synergy_button>
                <% end %>
              </div>
            </div>
          <% end %>
        <% end %>
      </div>
    </.synergy_modal>
    """
  end

  @doc """
  Renders the Link Repository modal (Browse VCS / Manual URL / Connect Provider).

  Shared by `RavnerWeb.AdminLive.Repositories` and
  `RavnerWeb.OwnershipLive.ProjectShow`. Pass `projects: []` when the modal is
  opened from a project context (the project is then implied and the project
  pickers are hidden).
  """
  attr :linking_repo?, :boolean, required: true
  attr :subtitle, :string, default: @link_repo_subtitle
  attr :modal_mode, :string, required: true
  attr :active_vcs_list, :list, required: true
  attr :browse_provider, :string, required: true
  attr :vcs_search_query, :string, required: true
  attr :vcs_loading?, :boolean, required: true
  attr :vcs_error, :string, default: nil
  attr :vcs_filtered_repos, :list, required: true
  attr :all_repositories, :list, required: true
  attr :projects, :list, required: true
  attr :manual_form, :any, required: true
  attr :connect_form, :any, required: true

  def link_repo_modal(assigns) do
    ~H"""
    <.synergy_modal
      id="link-repo-modal"
      dialog_id="link-repo-dialog"
      show={@linking_repo?}
      title="Link Repository"
      subtitle={@subtitle}
      on_close="close_link_repo"
      size={:lg}
    >
      <div>
        <%!-- Modal Mode Tabs --%>
        <div class="flex border-b border-neutral-200 dark:border-neutral-800 mb-4">
          <button
            :if={@active_vcs_list != []}
            type="button"
            phx-click="switch_modal_mode"
            phx-value-mode="browse"
            class={mode_tab_classes(@modal_mode == "browse")}
          >
            <.icon name="hero-code-bracket-square" class="w-3.5 h-3.5" />
            Browse VCS ({String.capitalize(@browse_provider)})
          </button>
          <button
            type="button"
            phx-click="switch_modal_mode"
            phx-value-mode="manual"
            class={mode_tab_classes(@modal_mode == "manual")}
          >
            <.icon name="hero-link" class="w-3.5 h-3.5" /> Manual URL
          </button>
          <button
            type="button"
            phx-click="switch_modal_mode"
            phx-value-mode="connect"
            class={mode_tab_classes(@modal_mode == "connect")}
          >
            <.icon name="hero-cog-6-tooth" class="w-3.5 h-3.5" /> Connect Provider
          </button>
        </div>

        <%= case @modal_mode do %>
          <% "browse" -> %>
            <.browse_vcs_panel
              active_vcs_list={@active_vcs_list}
              browse_provider={@browse_provider}
              vcs_search_query={@vcs_search_query}
              vcs_loading?={@vcs_loading?}
              vcs_error={@vcs_error}
              vcs_filtered_repos={@vcs_filtered_repos}
              all_repositories={@all_repositories}
              projects={@projects}
            />
          <% "manual" -> %>
            <.manual_repo_form manual_form={@manual_form} projects={@projects} />
          <% "connect" -> %>
            <.connect_provider_form connect_form={@connect_form} vcs_error={@vcs_error} />
        <% end %>
      </div>
    </.synergy_modal>
    """
  end

  defp browse_vcs_panel(assigns) do
    ~H"""
    <div class="space-y-4">
      <div :if={length(@active_vcs_list) > 1} class="flex items-center gap-2 mb-2">
        <span class="text-2xs text-neutral-400 font-mono">Provider:</span>
        <button
          :for={vcs <- @active_vcs_list}
          type="button"
          phx-click="select_browse_provider"
          phx-value-provider={vcs.provider}
          class={[
            "px-2.5 py-1 text-xs rounded-sm border transition-colors cursor-pointer",
            if(@browse_provider == vcs.provider,
              do:
                "bg-neutral-900 text-white border-neutral-900 dark:bg-neutral-100 dark:text-neutral-900",
              else:
                "bg-neutral-50 text-neutral-600 border-neutral-200 hover:bg-neutral-100 dark:bg-neutral-800 dark:text-neutral-300 dark:border-neutral-700"
            )
          ]}
        >
          {String.capitalize(vcs.provider)} ({vcs.workspace})
        </button>
      </div>

      <input
        type="text"
        name="query"
        value={@vcs_search_query}
        placeholder={"Search #{@browse_provider} repositories..."}
        phx-change="search_vcs"
        phx-keyup="search_vcs"
        phx-debounce="200"
        class="w-full px-3 py-2 border border-neutral-200 bg-white text-xs text-neutral-900 placeholder-neutral-400 focus:outline-none focus:border-neutral-900 dark:border-neutral-700 dark:bg-neutral-800 dark:text-neutral-100 dark:placeholder-neutral-500"
      />

      <%= cond do %>
        <% @vcs_loading? -> %>
          <div class="py-12 text-center text-xs text-neutral-400 flex flex-col items-center gap-2">
            <.icon name="hero-arrow-path" class="w-5 h-5 animate-spin text-neutral-400" />
            <span>Fetching repositories from {String.capitalize(@browse_provider)}...</span>
          </div>
        <% @vcs_error != nil -> %>
          <div class="p-3 text-xs text-red-700 bg-red-50 border border-red-200 dark:bg-red-950/40 dark:text-red-300 dark:border-red-900 flex items-start gap-2">
            <.icon name="hero-exclamation-triangle" class="w-4 h-4 shrink-0 mt-0.5" />
            <div class="flex-1">
              <p class="font-medium">Error loading repositories</p>
              <p class="mt-0.5">{@vcs_error}</p>
              <button
                type="button"
                phx-click="switch_modal_mode"
                phx-value-mode="connect"
                class="underline mt-1 block cursor-pointer"
              >
                Update workspace credentials &rarr;
              </button>
            </div>
          </div>
        <% @vcs_filtered_repos == [] -> %>
          <.synergy_empty_state
            icon="hero-code-bracket"
            title={
              if(@vcs_search_query != "",
                do: "No repositories matching \"#{@vcs_search_query}\".",
                else:
                  "No repositories found in connected #{String.capitalize(@browse_provider)} workspace."
              )
            }
          />
        <% true -> %>
          <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700 rounded-sm">
            <%= for repo <- @vcs_filtered_repos do %>
              <% is_linked =
                Enum.any?(@all_repositories, &(&1.url == repo.url || &1.external_id == repo.name)) %>
              <div class="p-3 hover:bg-neutral-50/50 transition-colors flex items-center justify-between gap-3 dark:hover:bg-neutral-700/50">
                <div class="min-w-0 flex-1">
                  <div class="flex items-center gap-2">
                    <span class="text-xs font-medium text-neutral-900 dark:text-neutral-100 truncate">
                      {repo.name}
                    </span>
                    <.synergy_badge tone={if(repo.is_private, do: :neutral, else: :success)}>
                      {if repo.is_private, do: "private", else: "public"}
                    </.synergy_badge>
                    <span :if={repo.main_language} class="text-3xs text-neutral-400 font-mono">
                      {repo.main_language}
                    </span>
                  </div>
                  <p
                    :if={repo.description && repo.description != ""}
                    class="text-2xs text-neutral-400 truncate mt-0.5"
                  >
                    {repo.description}
                  </p>
                </div>

                <div class="shrink-0">
                  <%= if is_linked do %>
                    <.synergy_badge tone={:neutral}>Linked</.synergy_badge>
                  <% else %>
                    <form phx-submit="link_vcs_repo" class="flex items-center gap-1.5">
                      <input type="hidden" name="url" value={repo.url} />
                      <input type="hidden" name="name" value={repo.name} />
                      <input type="hidden" name="provider" value={to_string(repo.provider)} />
                      <input type="hidden" name="main_language" value={repo.main_language || ""} />
                      <input type="hidden" name="description" value={repo.description || ""} />
                      <input
                        type="hidden"
                        name="default_branch"
                        value={repo.default_branch || "main"}
                      />

                      <select
                        :if={@projects != []}
                        name="project_id"
                        class="text-2xs py-1 px-1.5 border border-neutral-200 bg-white text-neutral-700 dark:border-neutral-700 dark:bg-neutral-800 dark:text-neutral-300 focus:outline-none"
                      >
                        <option value="">No Project</option>
                        <option :for={p <- @projects} value={p.id}>{p.name}</option>
                      </select>

                      <select
                        name="kind"
                        class="text-2xs py-1 px-1.5 border border-neutral-200 bg-white text-neutral-700 dark:border-neutral-700 dark:bg-neutral-800 dark:text-neutral-300 focus:outline-none"
                      >
                        <option value="website">Website</option>
                        <option value="api">API</option>
                        <option value="worker">Worker</option>
                        <option value="library">Library</option>
                        <option value="mobile">Mobile</option>
                        <option value="infrastructure">Infrastructure</option>
                        <option value="documentation">Docs</option>
                      </select>

                      <.synergy_button type="submit" variant={:line} size={:xs} icon="hero-plus">
                        Link
                      </.synergy_button>
                    </form>
                  <% end %>
                </div>
              </div>
            <% end %>
          </div>
      <% end %>
    </div>
    """
  end

  defp manual_repo_form(assigns) do
    ~H"""
    <.form for={@manual_form} phx-submit="save_manual_repo" class="space-y-4">
      <.input
        field={@manual_form[:url]}
        label="Repository URL"
        placeholder="https://bitbucket.org/workspace/repo or git@github.com:..."
        required
      />
      <.input
        :if={@projects != []}
        field={@manual_form[:project_id]}
        type="select"
        label="Assign to Project (Optional)"
        options={[{"-- No Project --", ""} | Enum.map(@projects, &{&1.name, &1.id})]}
      />
      <.input
        field={@manual_form[:kind]}
        type="select"
        label="Component Kind"
        options={[
          {"Website", "website"},
          {"API / Backend", "api"},
          {"Worker / Background Job", "worker"},
          {"Library / SDK", "library"},
          {"Mobile App", "mobile"},
          {"Infrastructure / IaC", "infrastructure"},
          {"Documentation", "documentation"}
        ]}
      />
      <.input
        field={@manual_form[:notes]}
        type="textarea"
        label="Notes (Optional)"
        placeholder="Component purpose, tech details, or architecture notes..."
        rows={3}
      />
      <div class="flex justify-end pt-2">
        <.synergy_button type="submit" variant={:filled} size={:sm}>
          Link Repository
        </.synergy_button>
      </div>
    </.form>
    """
  end

  defp connect_provider_form(assigns) do
    ~H"""
    <div class="space-y-4">
      <.form
        for={@connect_form}
        phx-change="validate_connect"
        phx-submit="save_vcs_connection"
        class="space-y-3"
      >
        <div class="grid grid-cols-1 gap-3">
          <.input
            field={@connect_form[:provider]}
            type="select"
            label="VCS Provider"
            options={[
              {"Bitbucket Cloud", "bitbucket"},
              {"GitHub", "github"},
              {"GitLab", "gitlab"}
            ]}
          />

          <% current_provider = to_string(@connect_form[:provider].value || "bitbucket") %>

          <%= case current_provider do %>
            <% "bitbucket" -> %>
              <.provider_hint title="Bitbucket Cloud (Access Token recommended)">
                <ul class="list-disc pl-4 space-y-1 text-2xs">
                  <li>
                    <strong>Access Token (Recommended):</strong>
                    Create a <em>Repository</em>
                    or <em>Workspace Access Token</em>
                    with <code>repository:read</code>
                    scope.
                    <span class="text-amber-700 dark:text-amber-400 font-medium">
                      Username is NOT needed (leave blank).
                    </span>
                  </li>
                  <li>
                    <strong>App Password (Legacy):</strong>
                    Create an App Password in Personal Settings with <code>Repositories: Read</code>. Username is required.
                  </li>
                </ul>
              </.provider_hint>
              <.input
                field={@connect_form[:workspace]}
                label="Workspace Slug / ID"
                placeholder="e.g. my-workspace (from bitbucket.org/my-workspace)"
                required
              />
              <.input
                field={@connect_form[:username]}
                label="Username (Optional — only for legacy App Passwords, leave blank for Access Tokens)"
                placeholder="Leave blank for Access Tokens"
              />
              <.input
                field={@connect_form[:token]}
                type="password"
                label="Access Token / App Password"
                placeholder="Bitbucket Access Token or App Password"
                required
              />
            <% "github" -> %>
              <.provider_hint title="GitHub (Personal Access Token)">
                <p class="text-2xs">
                  Create a Personal Access Token (classic with <code>repo</code>
                  scope, or fine-grained token with Repository permissions &rarr; Contents: Read).
                  <span class="text-amber-700 dark:text-amber-400 font-medium">
                    Username is NOT needed.
                  </span>
                </p>
              </.provider_hint>
              <.input
                field={@connect_form[:workspace]}
                label="Organization or Account Username"
                placeholder="e.g. my-org (or your GitHub username)"
                required
              />
              <.input
                field={@connect_form[:token]}
                type="password"
                label="Personal Access Token (PAT)"
                placeholder="ghp_... or github_pat_..."
                required
              />
            <% "gitlab" -> %>
              <.provider_hint title="GitLab (Project, Group, or Personal Access Token)">
                <p class="text-2xs">
                  Create an Access Token with <code>read_api</code>
                  and <code>read_repository</code>
                  scopes. Supports both gitlab.com and self-hosted instances.
                  <span class="text-amber-700 dark:text-amber-400 font-medium">
                    Username is NOT needed.
                  </span>
                </p>
              </.provider_hint>
              <.input
                field={@connect_form[:workspace]}
                label="Group Path or Project Namespace"
                placeholder="e.g. my-group"
                required
              />
              <.input
                field={@connect_form[:token]}
                type="password"
                label="Access Token"
                placeholder="glpat-..."
                required
              />
              <.input
                field={@connect_form[:base_url]}
                label="Self-Hosted API URL (Optional)"
                placeholder="https://gitlab.example.com/api/v4 (leave blank for gitlab.com)"
              />
          <% end %>
        </div>

        <div
          :if={@vcs_error}
          class="p-3 text-xs text-red-700 bg-red-50 border border-red-200 dark:bg-red-950/40 dark:text-red-300 dark:border-red-900"
        >
          {@vcs_error}
        </div>

        <div class="flex justify-end pt-2">
          <.synergy_button type="submit" variant={:filled} size={:sm}>
            Save Connection
          </.synergy_button>
        </div>
      </.form>
    </div>
    """
  end

  attr :title, :string, required: true
  slot :inner_block, required: true

  defp provider_hint(assigns) do
    ~H"""
    <div class="text-xs text-neutral-600 dark:text-neutral-400 bg-neutral-50 dark:bg-neutral-800/50 p-3 border border-neutral-200 dark:border-neutral-700 leading-relaxed rounded-sm">
      <p class="font-medium text-neutral-800 dark:text-neutral-200 mb-1">{@title}</p>
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp mode_tab_classes(true),
    do:
      "px-4 py-2 text-xs font-medium border-b-2 border-neutral-900 text-neutral-900 dark:border-neutral-100 dark:text-neutral-100 transition-colors flex items-center gap-1.5 cursor-pointer"

  defp mode_tab_classes(false),
    do:
      "px-4 py-2 text-xs font-normal border-b-2 border-transparent text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-300 transition-colors flex items-center gap-1.5 cursor-pointer"

  defp severity_tone(sev) do
    case String.downcase(to_string(sev || "")) do
      "critical" -> :danger
      "high" -> :warning
      "medium" -> :warning
      _ -> :neutral
    end
  end

  defp secret_status_tone("active"), do: :danger
  defp secret_status_tone("resolved"), do: :success
  defp secret_status_tone(_), do: :neutral
end
