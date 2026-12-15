defmodule RavnerWeb.DomainLive.VcsPanel do
  @moduledoc """
  LiveComponent managing domain connected source code repositories and VCS integration.
  Encapsulates repository cards, commit pulse, scanning/syncing actions, and the state of the
  repository linking modal (rendered by `RavnerWeb.Components.DomainModals`): Project Repositories,
  Browse VCS, Manual URL, and Connect Provider.
  """
  use RavnerWeb, :live_component

  alias Ravner.Domains
  alias Ravner.Integrations.VCS
  alias Ravner.Inventory
  alias RavnerWeb.Components.DomainModals
  alias RavnerWeb.VcsCoordinator
  import RavnerWeb.DomainComponents, only: [format_relative_timestamp: 1]

  defp notify_flash(socket, kind, msg), do: VcsCoordinator.notify_flash(socket, kind, msg)

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> assign(:linking_repo?, false)
     |> assign(:modal_mode, "browse")
     |> assign(:active_vcs, nil)
     |> assign(:active_vcs_list, [])
     |> assign(:browse_provider, "bitbucket")
     |> assign(:selected_provider, "bitbucket")
     |> assign(:vcs_repos, [])
     |> assign(:vcs_filtered_repos, [])
     |> assign(:vcs_loading?, false)
     |> assign(:vcs_search_query, "")
     |> assign(:vcs_error, nil)
     |> assign(:manual_form, to_form(%{}, as: :manual_repo))
     |> assign(
       :connect_form,
       to_form(%{"provider" => "bitbucket", "token_type" => "workspace"}, as: :connect)
     )}
  end

  @impl true
  def update(assigns, socket) do
    app_repo_ids =
      case assigns[:domain] do
        %{id: _} = domain ->
          domain
          |> Inventory.resolve_repositories_for_domain_with_source()
          |> Enum.filter(&(&1.source == :application))
          |> MapSet.new(& &1.repository.id)

        _ ->
          MapSet.new()
      end

    {:ok,
     socket
     |> assign(assigns)
     |> assign(:app_repo_ids, app_repo_ids)}
  end

  # ─── Modal open/close & tab navigation ─────────────────────────────────────

  @impl true
  def handle_event("open_link_repo", _params, socket) do
    if can_manage?(socket) do
      project_repos = socket.assigns[:project_repos] || []

      case VcsCoordinator.handle_open_link_repo(socket, project_repos: project_repos) do
        {:load_repos, socket, provider} -> load_vcs_repos(socket, provider)
        {:noreply, socket} -> {:noreply, socket}
      end
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission to link repositories.")}
    end
  end

  @impl true
  def handle_event("close_link_repo", _params, socket) do
    VcsCoordinator.handle_close_link_repo(socket)
  end

  @impl true
  def handle_event("switch_modal_mode", %{"mode" => mode}, socket) do
    case VcsCoordinator.handle_switch_modal_mode(socket, mode) do
      {:load_repos, socket, provider} -> load_vcs_repos(socket, provider)
      {:noreply, socket} -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event("select_browse_provider", %{"provider" => provider}, socket) do
    case VcsCoordinator.handle_select_browse_provider(socket, provider) do
      {:load_repos, socket, provider} -> load_vcs_repos(socket, provider)
      {:noreply, socket} -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event("search_vcs", %{"query" => query}, socket) do
    VcsCoordinator.handle_search_vcs(socket, query)
  end

  # ─── Repository actions: linking, syncing, scanning, unlinking ─────────────

  @impl true
  def handle_event("link_project_repo", %{"repo_id" => repo_id}, socket) do
    if can_manage?(socket) do
      source_repo = Inventory.get_project_repository!(repo_id)
      domain = socket.assigns.domain
      actor = socket.assigns.current_scope.user
      is_primary = is_nil(socket.assigns.primary_repo)

      case Inventory.update_project_repository(
             source_repo,
             %{domain_id: domain.id, is_primary: is_primary},
             actor: actor
           ) do
        {:ok, updated} ->
          VCS.sync_repository_metadata_async(updated, actor: actor)

          if is_primary do
            Domains.update_domain(domain, %{repository_url: updated.url}, actor: actor)
          end

          Domains.sync_all_vcs_tech_evidence_for_domain(domain.id)
          send(self(), {:vcs_repo_changed, domain.id})

          {:noreply,
           socket
           |> assign(:linking_repo?, false)
           |> put_flash(
             :info,
             "Repository '#{updated.external_id || updated.url}' linked to domain."
           )}

        {:error, _} ->
          {:noreply, notify_flash(socket, :error, "Failed to link project repository.")}
      end
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission to link repositories.")}
    end
  end

  @impl true
  def handle_event("link_vcs_repo", params, socket) do
    if can_manage?(socket) do
      domain = socket.assigns.domain
      actor = socket.assigns.current_scope.user
      url = params["url"]
      name = params["name"]
      kind = params["kind"] || "website"
      main_language = params["main_language"]
      description = params["description"]
      default_branch = params["default_branch"] || "main"
      is_primary = is_nil(socket.assigns.primary_repo)

      provider =
        params["provider"] || socket.assigns[:browse_provider] ||
          VCS.detect_provider_from_url(url)

      attrs = %{
        url: url,
        domain_id: domain.id,
        project_id: domain.project_id,
        kind: kind,
        provider: provider,
        external_id: name,
        main_language: main_language,
        notes: description,
        default_branch: default_branch,
        is_primary: is_primary
      }

      case Inventory.create_project_repository(attrs, actor: actor) do
        {:ok, created} ->
          VCS.sync_repository_metadata_async(created, actor: actor)

          if is_primary do
            Domains.update_domain(domain, %{repository_url: url}, actor: actor)
          end

          Domains.sync_all_vcs_tech_evidence_for_domain(domain.id)
          send(self(), {:vcs_repo_changed, domain.id})

          {:noreply,
           socket
           |> assign(:linking_repo?, false)
           |> put_flash(:info, "Repository '#{name}' linked to domain.")}

        {:error, :forbidden} ->
          {:noreply,
           notify_flash(socket, :error, "You do not have permission to link repositories.")}

        {:error, changeset} ->
          err = format_errors(changeset)
          {:noreply, notify_flash(socket, :error, "Failed to link repository: #{err}")}
      end
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission to link repositories.")}
    end
  end

  @impl true
  def handle_event("save_manual_repo", %{"manual_repo" => params}, socket) do
    if can_manage?(socket) do
      url = String.trim(params["url"] || "")
      kind = params["kind"] || "website"
      notes = params["notes"]
      domain = socket.assigns.domain
      actor = socket.assigns.current_scope.user
      is_primary = is_nil(socket.assigns.primary_repo)

      if url == "" do
        {:noreply, notify_flash(socket, :error, "Repository URL cannot be blank.")}
      else
        provider = VCS.detect_provider_from_url(url)
        slug = VCS.extract_slug_from_url(url)

        attrs = %{
          url: url,
          domain_id: domain.id,
          project_id: domain.project_id,
          kind: kind,
          provider: provider,
          external_id: slug,
          notes: notes,
          is_primary: is_primary
        }

        case Inventory.create_project_repository(attrs, actor: actor) do
          {:ok, created} ->
            maybe_sync_bitbucket_async(provider, created, actor)
            maybe_update_primary_repo_url(is_primary, domain, url, actor)

            Domains.sync_all_vcs_tech_evidence_for_domain(domain.id)
            send(self(), {:vcs_repo_changed, domain.id})

            {:noreply,
             socket
             |> assign(:linking_repo?, false)
             |> put_flash(:info, "Repository linked to domain successfully.")}

          {:error, :forbidden} ->
            {:noreply,
             notify_flash(socket, :error, "You do not have permission to link repositories.")}

          {:error, changeset} ->
            err = format_errors(changeset)
            {:noreply, notify_flash(socket, :error, "Failed to link repository: #{err}")}
        end
      end
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission to link repositories.")}
    end
  end

  @impl true
  def handle_event("validate_connect", %{"connect" => params}, socket) do
    VcsCoordinator.handle_validate_connect(socket, params)
  end

  @impl true
  def handle_event("save_vcs_connection", %{"connect" => params}, socket) do
    if can_manage?(socket) do
      case VcsCoordinator.handle_save_vcs_connection(socket, params, &notify_flash/3) do
        {:load_repos, socket, provider} -> load_vcs_repos(socket, provider)
        {:noreply, socket} -> {:noreply, socket}
      end
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission.")}
    end
  end

  @impl true
  def handle_event("save_bitbucket_connection", params, socket) do
    handle_event("save_vcs_connection", params, socket)
  end

  @impl true
  def handle_event("sync_repo", %{"id" => id}, socket) do
    if can_manage?(socket) do
      VcsCoordinator.handle_sync_repo(socket, id, &notify_flash/3, fn socket, _synced ->
        Domains.sync_all_vcs_tech_evidence_for_domain(socket.assigns.domain.id)
        send(self(), {:vcs_repo_changed, socket.assigns.domain.id})
        socket
      end)
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission.")}
    end
  end

  @impl true
  def handle_event("scan_repo", %{"id" => id}, socket) do
    if can_scan?(socket) do
      VcsCoordinator.handle_scan_repo(socket, id, &notify_flash/3, fn socket, _repo, _vulns ->
        send(self(), {:vcs_repo_changed, socket.assigns.domain.id})
        socket
      end)
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission to scan repositories.")}
    end
  end

  @impl true
  def handle_event("set_primary_repo", %{"id" => id}, socket) do
    if can_manage?(socket) do
      domain = socket.assigns.domain
      actor = socket.assigns.current_scope.user

      case Inventory.set_primary_repository_for_domain(id, domain.id, actor) do
        {:ok, updated} ->
          Domains.sync_all_vcs_tech_evidence_for_domain(domain.id)
          Domains.update_domain(domain, %{repository_url: updated.url}, actor: actor)
          send(self(), {:vcs_repo_changed, domain.id})

          {:noreply,
           put_flash(
             socket,
             :info,
             "Repository '#{updated.external_id || updated.url}' set as primary."
           )}

        {:error, _} ->
          {:noreply, notify_flash(socket, :error, "Failed to set primary repository.")}
      end
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission.")}
    end
  end

  @impl true
  def handle_event("unlink_repo", %{"id" => id}, socket) do
    if can_manage?(socket) do
      repo = Inventory.get_project_repository!(id)
      actor = socket.assigns.current_scope.user
      domain = socket.assigns.domain

      res =
        if repo.domain_id == domain.id and is_nil(repo.project_id) do
          Inventory.delete_project_repository(repo, actor: actor)
        else
          Inventory.update_project_repository(repo, %{domain_id: nil, is_primary: false},
            actor: actor
          )
        end

      case res do
        {:ok, _} ->
          update_domain_primary_after_unlink(domain, repo, actor)
          Domains.sync_all_vcs_tech_evidence_for_domain(domain.id)
          send(self(), {:vcs_repo_changed, domain.id})

          {:noreply, notify_flash(socket, :info, "Repository unlinked from domain.")}

        {:error, _} ->
          {:noreply, notify_flash(socket, :error, "Failed to unlink repository.")}
      end
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission.")}
    end
  end

  # ─── Helpers ───────────────────────────────────────────────────────────────

  defp maybe_sync_bitbucket_async("bitbucket", created, actor) do
    VCS.sync_repository_metadata_async(created, actor: actor)
  end

  defp maybe_sync_bitbucket_async(_provider, _created, _actor), do: :ok

  defp maybe_update_primary_repo_url(true, domain, url, actor),
    do: Domains.update_domain(domain, %{repository_url: url}, actor: actor)

  defp maybe_update_primary_repo_url(_is_primary, _domain, _url, _actor), do: :ok

  defp update_domain_primary_after_unlink(domain, repo, actor) do
    remaining = Inventory.list_domain_repositories(domain.id)

    cond do
      repo.is_primary and remaining != [] ->
        [new_primary | _] = remaining
        Inventory.set_primary_repository_for_domain(new_primary.id, domain.id, actor)

      domain.repository_url == repo.url ->
        Domains.update_domain(domain, %{repository_url: nil}, actor: actor)

      true ->
        :ok
    end
  end

  defp load_vcs_repos(socket, provider) do
    case VCS.list_repositories(provider) do
      {:ok, repos} ->
        {:noreply,
         socket
         |> assign(:vcs_repos, repos)
         |> assign(:vcs_filtered_repos, repos)
         |> assign(:vcs_loading?, false)
         |> assign(:vcs_error, nil)}

      {:error, reason} ->
        {:noreply,
         socket
         |> assign(:vcs_loading?, false)
         |> assign(:vcs_error, reason)}
    end
  end

  defp can_manage?(socket) do
    case socket.assigns[:can_manage?] do
      nil ->
        scope = socket.assigns[:current_scope]
        scope && (scope.admin? || scope.editor?)

      val ->
        val
    end
  end

  defp can_scan?(socket) do
    case socket.assigns[:can_scan?] do
      nil -> can_manage?(socket)
      val -> val
    end
  end

  defp format_errors(err), do: VcsCoordinator.format_errors(err)

  # ─── Render template ───────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <div id="vcs-panel-component">
      <%!-- Source Code & Repositories Card --%>
      <div class="card-line" id="domain-repository-card">
        <div class="flex items-center justify-between mb-4">
          <RavnerWeb.DS.panel_title>
            <.icon name="hero-code-bracket" class="w-4 h-4 text-neutral-500" />
            Source Code & Repositories
            <%= if @domain_repos != [] do %>
              <span class="text-xs font-normal text-neutral-400">
                ({length(@domain_repos)})
              </span>
            <% end %>
          </RavnerWeb.DS.panel_title>
          <%= if @can_manage? and @domain_repos != [] do %>
            <button
              type="button"
              phx-click="open_link_repo"
              phx-target={@myself}
              id="link-domain-repo-btn"
              class="btn-line text-2xs py-1 px-2.5 inline-flex items-center gap-1.5"
            >
              <.icon name="hero-plus" class="w-3.5 h-3.5" /> Link Repository
            </button>
          <% end %>
        </div>

        <%= if @domain_repos != [] do %>
          <div class="divide-y divide-neutral-100 dark:divide-neutral-800 border border-neutral-200 dark:border-neutral-700 rounded-md">
            <%= for repo <- @domain_repos do %>
              <% is_primary = repo.id == (@primary_repo && @primary_repo.id) %>
              <div
                class="p-4 flex items-start justify-between gap-4 hover:bg-neutral-50/50 dark:hover:bg-neutral-800/40 transition-colors"
                id={"domain-repo-row-#{repo.id}"}
              >
                <div class="flex items-start gap-3 min-w-0 flex-1">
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
                    <div class="flex items-center gap-2 flex-wrap">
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

                      <%= if is_primary do %>
                        <span
                          class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-semibold bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950 dark:text-emerald-300 dark:border-emerald-800"
                          title="Primary code repository for this domain"
                        >
                          Primary
                        </span>
                      <% else %>
                        <%= cond do %>
                          <% MapSet.member?(@app_repo_ids, repo.id) -> %>
                            <span
                              class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border bg-indigo-50 text-indigo-700 border-indigo-200 dark:bg-indigo-950 dark:text-indigo-300 dark:border-indigo-800"
                              title="Inherited from assigned Application"
                            >
                              Application Repo
                            </span>
                          <% repo.domain_id == @domain.id -> %>
                            <span
                              class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border bg-neutral-100 text-neutral-600 border-neutral-200 dark:bg-neutral-800 dark:text-neutral-400 dark:border-neutral-700"
                              title="Domain component repository"
                            >
                              Component
                            </span>
                          <% true -> %>
                            <span
                              class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border bg-amber-50 text-amber-700 border-amber-200 dark:bg-amber-950 dark:text-amber-300 dark:border-amber-800"
                              title="Shared from assigned project"
                            >
                              Project Repo
                            </span>
                        <% end %>
                      <% end %>

                      <%= if repo.default_branch do %>
                        <span class="text-4xs text-neutral-400 font-mono flex items-center gap-1">
                          <.icon name="hero-arrow-path" class="w-3 h-3" />
                          {repo.default_branch}
                        </span>
                      <% end %>

                      <%!-- Security / SCA status badge --%>
                      <%= case repo.scan_status do %>
                        <% "clean" -> %>
                          <span
                            class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950 dark:text-emerald-300 dark:border-emerald-800 inline-flex items-center gap-1"
                            title="0 known dependencies vulnerabilities discovered"
                          >
                            <.icon
                              name="hero-shield-check"
                              class="w-3 h-3 text-emerald-600"
                            /> Clean
                          </span>
                        <% "vulnerable" -> %>
                          <.link
                            navigate={~p"/domains/#{@domain.id}/security?tab=cves"}
                            class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-red-50 text-red-700 border-red-200 dark:bg-red-950 dark:text-red-300 dark:border-red-800 hover:bg-red-100 dark:hover:bg-red-900 inline-flex items-center gap-1 transition-colors"
                            title={"#{repo.vulnerability_count} vulnerabilities detected. Click to view in security report."}
                          >
                            <.icon
                              name="hero-shield-exclamation"
                              class="w-3 h-3 text-red-600"
                            />
                            <span>{repo.vulnerability_count} CVEs</span>
                            <%= if repo.critical_vuln_count > 0 do %>
                              <span class="font-semibold text-4xs">
                                ({repo.critical_vuln_count} crit)
                              </span>
                            <% end %>
                          </.link>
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
                            <span>
                              • {format_relative_timestamp(repo.last_commit_at)}
                            </span>
                          <% end %>
                        </span>
                      </div>
                    <% else %>
                      <div class="mt-1.5 text-xs text-neutral-400 italic flex items-center gap-1">
                        <.icon name="hero-clock" class="w-3 h-3" />
                        <span>No commit history synced yet</span>
                      </div>
                    <% end %>

                    <%!-- Tech Stack detected from repo --%>
                    <%= if repo.technology || repo.main_language do %>
                      <div class="mt-2.5 flex items-center gap-1.5 flex-wrap">
                        <span class="text-4xs uppercase tracking-wider text-neutral-400 font-medium mr-1">
                          Repo Stack:
                        </span>
                        <%= for tech <- String.split(repo.technology || repo.main_language || "", ",", trim: true) do %>
                          <span class="text-3xs px-2 py-0.5 rounded border border-neutral-200 bg-neutral-50 text-neutral-700 dark:border-neutral-700 dark:bg-neutral-800 dark:text-neutral-300 font-mono">
                            {String.trim(tech)}
                          </span>
                        <% end %>
                      </div>
                    <% end %>
                  </div>
                </div>

                <div class="flex items-center gap-2 shrink-0">
                  <button
                    type="button"
                    phx-click="scan_repo"
                    phx-target={@myself}
                    phx-value-id={repo.id}
                    id={"scan-domain-repo-#{repo.id}"}
                    class="btn-line text-2xs py-1 px-2 inline-flex items-center gap-1 text-emerald-700 border-emerald-300 hover:bg-emerald-50 dark:text-emerald-300 dark:border-emerald-700 dark:hover:bg-emerald-950"
                    title="Scan repository dependencies for CVE vulnerabilities via OSV.dev"
                  >
                    <.icon name="hero-shield-check" class="w-3.5 h-3.5" /> Scan
                  </button>

                  <button
                    type="button"
                    phx-click="sync_repo"
                    phx-target={@myself}
                    phx-value-id={repo.id}
                    class="btn-line text-2xs py-1 px-2 inline-flex items-center gap-1"
                    title="Sync latest commits and tech stack"
                  >
                    <.icon name="hero-arrow-path" class="w-3.5 h-3.5" /> Sync
                  </button>

                  <%= if @can_manage? do %>
                    <%= if not is_primary do %>
                      <button
                        type="button"
                        phx-click="set_primary_repo"
                        phx-target={@myself}
                        phx-value-id={repo.id}
                        id={"set-primary-repo-#{repo.id}"}
                        class="text-2xs text-neutral-500 hover:text-neutral-900 underline dark:text-neutral-400 dark:hover:text-neutral-200"
                        title="Designate as primary repository for this domain"
                      >
                        Make Primary
                      </button>
                    <% end %>

                    <button
                      type="button"
                      phx-click="unlink_repo"
                      phx-target={@myself}
                      phx-value-id={repo.id}
                      data-confirm="Are you sure you want to unlink this repository from the domain?"
                      class="p-1 text-neutral-400 hover:text-red-600 transition-colors"
                      title="Unlink repository"
                    >
                      <.icon name="hero-trash" class="w-4 h-4" />
                    </button>
                  <% end %>
                </div>
              </div>
            <% end %>
          </div>
        <% else %>
          <div class="py-6 text-center border border-dashed border-neutral-200 bg-neutral-50/50 dark:border-neutral-700 dark:bg-neutral-800/50 rounded">
            <.icon
              name="hero-code-bracket"
              class="w-8 h-8 text-neutral-400 dark:text-neutral-300 mx-auto mb-2"
            />
            <p class="text-xs font-normal text-neutral-400 max-w-sm mx-auto mb-3">
              No code repository linked to this domain. Link a Bitbucket, GitHub, or GitLab repo to monitor commits, branch, and enrich technical stack evidence.
            </p>
            <%= if @can_manage? do %>
              <button
                type="button"
                phx-click="open_link_repo"
                phx-target={@myself}
                id="link-domain-repo-btn"
                class="btn-line text-xs py-1 px-3 inline-flex items-center gap-1"
              >
                <.icon name="hero-plus" class="w-3.5 h-3.5" /> Link Repository
              </button>
            <% end %>
          </div>
        <% end %>
      </div>

      <DomainModals.link_repo_modal
        :if={@linking_repo?}
        target={@myself}
        domain={@domain}
        project_repos={@project_repos}
        primary_repo={@primary_repo}
        active_vcs_list={@active_vcs_list}
        browse_provider={@browse_provider}
        modal_mode={@modal_mode}
        vcs_search_query={@vcs_search_query}
        vcs_loading?={@vcs_loading?}
        vcs_error={@vcs_error}
        vcs_filtered_repos={@vcs_filtered_repos}
        manual_form={@manual_form}
        connect_form={@connect_form}
      />
    </div>
    """
  end
end
