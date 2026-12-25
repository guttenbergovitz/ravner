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
  alias RavnerWeb.DomainLive.RepoScanMessage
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
     |> assign(:repo_busy, %{})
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
      start_repo_action(socket, id, :sync)
    else
      {:noreply, notify_flash(socket, :error, "You do not have permission.")}
    end
  end

  @impl true
  def handle_event("scan_repo", %{"id" => id}, socket) do
    if can_scan?(socket) do
      start_repo_action(socket, id, :scan)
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
      <RavnerWeb.DS.card id="domain-repository-card" class="p-6">
        <div class="flex flex-wrap items-start justify-between gap-3">
          <RavnerWeb.DS.panel_title>
            Source code and repositories
            <span :if={@domain_repos != []} class="font-sans text-sm font-normal text-(--muted)">
              ({length(@domain_repos)})
            </span>
          </RavnerWeb.DS.panel_title>
          <RavnerWeb.DS.button
            :if={@can_manage? and @domain_repos != []}
            id="link-domain-repo-btn"
            size={:xs}
            phx-click="open_link_repo"
            phx-target={@myself}
          >
            <.icon name="hero-plus" class="size-3.5" /> Link repository
          </RavnerWeb.DS.button>
        </div>

        <%= if @domain_repos != [] do %>
          <ul class="mt-5 flex flex-col gap-3">
            <li
              :for={repo <- @domain_repos}
              id={"domain-repo-row-#{repo.id}"}
              class="flex flex-wrap items-start justify-between gap-4 rounded-[9px] border border-(--border) p-4"
            >
              <div class="min-w-0 flex-1">
                <div class="flex flex-wrap items-center gap-2">
                  <.icon name="hero-code-bracket-square" class="size-4 shrink-0 text-(--muted)" />
                  <a
                    href={repo.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="inline-flex items-center gap-1 text-sm font-medium text-(--text-strong) hover:underline"
                  >
                    {repo.external_id || repo.url}
                    <.icon name="hero-arrow-top-right-on-square" class="size-3 text-(--muted)" />
                  </a>
                  <RavnerWeb.DS.tag>{repo.provider || "git"}</RavnerWeb.DS.tag>
                  <RavnerWeb.DS.tag>{repo.kind}</RavnerWeb.DS.tag>

                  <%= cond do %>
                    <% repo.id == (@primary_repo && @primary_repo.id) -> %>
                      <RavnerWeb.DS.status_badge
                        tone={:success}
                        title="Primary code repository for this domain"
                      >
                        Primary
                      </RavnerWeb.DS.status_badge>
                    <% MapSet.member?(@app_repo_ids, repo.id) -> %>
                      <RavnerWeb.DS.status_badge
                        tone={:info}
                        title="Inherited from an assigned application"
                      >
                        Application repo
                      </RavnerWeb.DS.status_badge>
                    <% repo.domain_id == @domain.id -> %>
                      <RavnerWeb.DS.status_badge tone={:neutral} title="Domain component repository">
                        Component
                      </RavnerWeb.DS.status_badge>
                    <% true -> %>
                      <RavnerWeb.DS.status_badge
                        tone={:warning}
                        title="Assigned to the project only. Its findings are not counted for this domain."
                      >
                        Project repo
                      </RavnerWeb.DS.status_badge>
                  <% end %>

                  <span
                    :if={repo.default_branch}
                    class="inline-flex items-center gap-1 text-xs text-(--muted)"
                  >
                    <.icon name="hero-arrow-path" class="size-3" />
                    {repo.default_branch}
                  </span>

                  <%= case repo.scan_status do %>
                    <% "clean" -> %>
                      <RavnerWeb.DS.status_badge
                        tone={:success}
                        title="No known dependency vulnerabilities"
                      >
                        Clean
                      </RavnerWeb.DS.status_badge>
                    <% "vulnerable" -> %>
                      <.link
                        navigate={findings_path(@domain, repo, @app_repo_ids)}
                        title={"#{repo.vulnerability_count} vulnerabilities detected. Open the details."}
                      >
                        <RavnerWeb.DS.status_badge tone={:danger}>
                          {repo.vulnerability_count} CVEs{if repo.critical_vuln_count > 0,
                            do: " (#{repo.critical_vuln_count} critical)",
                            else: ""}
                        </RavnerWeb.DS.status_badge>
                      </.link>
                    <% "incomplete" -> %>
                      <.link
                        navigate={findings_path(@domain, repo, @app_repo_ids)}
                        title="The last scan could not cover all manifests. Listed CVEs may be out of date; absence is not proof of safety."
                      >
                        <RavnerWeb.DS.status_badge tone={:warning}>
                          {repo.vulnerability_count} CVEs · last scan incomplete
                        </RavnerWeb.DS.status_badge>
                      </.link>
                    <% "scanning" -> %>
                      <RavnerWeb.DS.status_badge tone={:info}>
                        <.icon name="hero-arrow-path" class="size-3 animate-spin" /> Scanning
                      </RavnerWeb.DS.status_badge>
                    <% "unverified" -> %>
                      <RavnerWeb.DS.status_badge
                        tone={:warning}
                        title="Scanned, but not enough evidence to call it clean. Add or fix the lockfile."
                      >
                        Unverified
                      </RavnerWeb.DS.status_badge>
                    <% _ -> %>
                      <RavnerWeb.DS.status_badge
                        tone={:neutral}
                        title="Dependencies not yet scanned for CVEs"
                      >
                        Unscanned
                      </RavnerWeb.DS.status_badge>
                  <% end %>
                </div>

                <%= if repo.last_commit_hash do %>
                  <div class="mt-2 flex flex-wrap items-center gap-2 text-xs text-(--muted)">
                    <RavnerWeb.DS.tag>{String.slice(repo.last_commit_hash, 0, 7)}</RavnerWeb.DS.tag>
                    <span class="max-w-sm truncate text-(--text)">{repo.last_commit_message}</span>
                    <span>
                      by {repo.last_commit_author || "committer"}<span :if={repo.last_commit_at}> · {format_relative_timestamp(repo.last_commit_at)}</span>
                    </span>
                  </div>
                <% else %>
                  <p class="mt-2 text-xs text-(--muted)">No commit history synced yet.</p>
                <% end %>

                <div
                  :if={repo.technology || repo.main_language}
                  class="mt-3 flex flex-wrap items-center gap-1.5"
                >
                  <span class="text-xs text-(--muted)">Stack</span>
                  <RavnerWeb.DS.tag :for={
                    tech <- String.split(repo.technology || repo.main_language || "", ",", trim: true)
                  }>
                    {String.trim(tech)}
                  </RavnerWeb.DS.tag>
                </div>
              </div>

              <div class="flex shrink-0 flex-wrap items-center gap-2">
                <RavnerWeb.DS.button
                  id={"scan-domain-repo-#{repo.id}"}
                  size={:xs}
                  phx-click="scan_repo"
                  phx-target={@myself}
                  phx-value-id={repo.id}
                  disabled={Map.has_key?(@repo_busy, repo.id)}
                  title="Scan repository dependencies for CVEs via OSV.dev"
                >
                  <.icon
                    name={
                      if @repo_busy[repo.id] == :scan,
                        do: "hero-arrow-path",
                        else: "hero-shield-check"
                    }
                    class={["size-3.5", @repo_busy[repo.id] == :scan && "animate-spin"]}
                  />
                  {if @repo_busy[repo.id] == :scan, do: "Scanning…", else: "Scan"}
                </RavnerWeb.DS.button>
                <RavnerWeb.DS.button
                  size={:xs}
                  phx-click="sync_repo"
                  phx-target={@myself}
                  phx-value-id={repo.id}
                  disabled={Map.has_key?(@repo_busy, repo.id)}
                  title="Sync latest commits and tech stack"
                >
                  <.icon
                    name="hero-arrow-path"
                    class={["size-3.5", @repo_busy[repo.id] == :sync && "animate-spin"]}
                  />
                  {if @repo_busy[repo.id] == :sync, do: "Syncing…", else: "Sync"}
                </RavnerWeb.DS.button>

                <%= if @can_manage? do %>
                  <RavnerWeb.DS.button
                    :if={repo.id != (@primary_repo && @primary_repo.id)}
                    id={"set-primary-repo-#{repo.id}"}
                    size={:xs}
                    phx-click="set_primary_repo"
                    phx-target={@myself}
                    phx-value-id={repo.id}
                    title="Designate as the primary repository for this domain"
                  >
                    Make primary
                  </RavnerWeb.DS.button>
                  <RavnerWeb.DS.button
                    size={:xs}
                    aria-label="Unlink repository"
                    title="Unlink repository"
                    phx-click="unlink_repo"
                    phx-target={@myself}
                    phx-value-id={repo.id}
                    data-confirm="Unlink this repository from the domain?"
                  >
                    <.icon name="hero-trash" class="size-3.5" />
                  </RavnerWeb.DS.button>
                <% end %>
              </div>
            </li>
          </ul>
        <% else %>
          <RavnerWeb.DS.empty_block title="No code repository linked" class="mt-5">
            Link a Bitbucket, GitHub or GitLab repository to monitor commits, branches and the tech stack.
            <div :if={@can_manage?} class="mt-4">
              <RavnerWeb.DS.button
                id="link-domain-repo-btn"
                size={:xs}
                phx-click="open_link_repo"
                phx-target={@myself}
              >
                <.icon name="hero-plus" class="size-3.5" /> Link repository
              </RavnerWeb.DS.button>
            </div>
          </RavnerWeb.DS.empty_block>
        <% end %>
      </RavnerWeb.DS.card>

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

  @impl true
  def handle_async({:repo_action, repo_id, action}, result, socket) do
    socket = update(socket, :repo_busy, &Map.delete(&1, repo_id))
    domain_id = socket.assigns.domain.id

    case {action, result} do
      {:scan, {:ok, {:ok, %{repository: updated} = result}}} ->
        {level, summary} = RepoScanMessage.for_results([result])
        msg = "#{updated.external_id || updated.url}: #{summary}"

        send(self(), {:vcs_repo_changed, domain_id})
        {:noreply, notify_flash(socket, level, msg)}

      {:sync, {:ok, {:ok, synced}}} ->
        Domains.sync_all_vcs_tech_evidence_for_domain(domain_id)
        send(self(), {:vcs_repo_changed, domain_id})

        msg = "Repository '#{synced.external_id || synced.url}' synced successfully."
        {:noreply, notify_flash(socket, :info, msg)}

      {:scan, {:ok, {:error, reason}}} ->
        {:noreply, notify_flash(socket, :error, "Repository scan failed: #{reason}")}

      {:sync, {:ok, {:error, reason}}} ->
        {:noreply, notify_flash(socket, :error, "Sync failed: #{reason}")}

      {_action, {:exit, _reason}} ->
        {:noreply, notify_flash(socket, :error, "Repository action crashed. Check the logs.")}
    end
  end

  defp start_repo_action(socket, repo_id, action) do
    if Map.has_key?(socket.assigns.repo_busy, repo_id) do
      {:noreply, socket}
    else
      repo = Inventory.get_project_repository!(repo_id)
      actor = socket.assigns.current_scope.user

      work =
        case action do
          :scan -> fn -> Inventory.scan_project_repository(repo) end
          :sync -> fn -> VCS.sync_repository_metadata(repo, actor: actor) end
        end

      {:noreply,
       socket
       |> update(:repo_busy, &Map.put(&1, repo_id, action))
       |> start_async({:repo_action, repo_id, action}, work)}
    end
  end

  # An unassigned project repository has no findings in the domain report: go to the project.
  defp findings_path(domain, repo, app_repo_ids) do
    if repo.domain_id == domain.id or MapSet.member?(app_repo_ids, repo.id),
      do: ~p"/domains/#{domain.id}/security?tab=cves",
      else: ~p"/ownership/projects/#{repo.project_id}?tab=repositories&repo=#{repo.id}"
  end
end
