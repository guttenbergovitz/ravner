defmodule RavnerWeb.Components.DomainModals do
  @moduledoc """
  Synergy modals for the domain views.

  Covers the bulk action confirmation and the Add/Import Domain form of
  `RavnerWeb.DomainLive.Index`, the finding detail of
  `RavnerWeb.DomainLive.SecurityReport`, and the security findings and link
  repository modals rendered by the domain LiveComponents.

  LiveComponent callers pass `target={@myself}` so the close bindings of the
  modal are routed back to the component, like the events inside the body.
  """
  use RavnerWeb, :html

  @doc """
  Confirmation modal for bulk domain actions (delete, scans, lifecycle and ownership changes).
  """
  attr :bulk_action, :any, default: nil
  attr :selected_ids, :any, required: true
  attr :facets, :map, required: true
  attr :bulk_include_subdomains, :boolean, default: false

  def bulk_action_modal(assigns) do
    assigns =
      if assigns.bulk_action != nil do
        count = MapSet.size(assigns.selected_ids)

        assign(assigns,
          count: count,
          title: bulk_title(assigns.bulk_action, count, assigns.facets)
        )
      else
        assign(assigns, count: 0, title: nil)
      end

    ~H"""
    <.synergy_modal
      :if={@bulk_action != nil}
      id="domain-bulk-action-modal"
      show={true}
      title={@title}
      on_close="bulk_action_cancel"
      size={:md}
    >
      <p class="text-sm font-normal text-neutral-500">
        <%= case @bulk_action do %>
          <% :delete -> %>
            This action cannot be undone.
          <% :scan -> %>
            All scans will run in parallel background tasks.
          <% :security_scan -> %>
            In-process security audit (curated secret probes, TLS 1.0/1.1 & security headers, port verification) will run in parallel background tasks.
          <% _ -> %>
            This will update the selected metadata for all target domains.
        <% end %>
        <%= if @bulk_include_subdomains && @bulk_action in [:delete, :scan, :security_scan] do %>
          <br />
          <span class="text-neutral-900 font-normal dark:text-neutral-100">
            This will also include all their subdomains.
          </span>
        <% end %>
      </p>
      <:footer>
        <button
          phx-click="bulk_action_execute"
          class={[
            "btn-line-filled flex-1 justify-center text-xs py-2.5",
            @bulk_action == :delete && "!bg-red-600 !border-red-600"
          ]}
        >
          Confirm
        </button>
        <button phx-click="bulk_action_cancel" class="btn-line flex-1 justify-center text-xs py-2.5">
          Cancel
        </button>
      </:footer>
    </.synergy_modal>
    """
  end

  defp bulk_title(:delete, count, _facets), do: "Delete #{count} domains?"
  defp bulk_title(:scan, count, _facets), do: "Scan #{count} domains?"

  defp bulk_title(:security_scan, count, _facets),
    do: "Run security scan on #{count} domains?"

  defp bulk_title({:lifecycle, state}, count, _facets),
    do: "Set #{count} domains to #{state}?"

  defp bulk_title({:brand, id}, count, facets),
    do: "Assign #{count} domains to #{facet_name(facets.brands, id, "Brand")}?"

  defp bulk_title({:org, id}, count, facets),
    do: "Assign #{count} domains to #{facet_name(facets.organizations, id, "Org")}?"

  defp bulk_title({:project, id}, count, facets),
    do: "Assign #{count} domains to #{facet_name(facets.projects, id, "Project")}?"

  defp facet_name(entries, id, fallback) do
    case Enum.find(entries, fn {entry_id, _, _} -> entry_id == id end) do
      nil -> fallback
      {_entry_id, name, _count} -> name
    end
  end

  @doc """
  Add Domain / Import Domains modal, driven by the `live_action` of `RavnerWeb.DomainLive.Index`.
  """
  attr :live_action, :atom, default: nil
  attr :form, :any, default: nil
  attr :import_results, :any, default: nil

  def domain_form_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@live_action in [:new, :import]}
      id="domain-form-modal"
      show={true}
      title={if(@live_action == :new, do: "Add Domain", else: "Import Domains")}
      on_close="close_modal"
      size={:md}
    >
      <%= case @live_action do %>
        <% :new -> %>
          <.form
            for={@form}
            phx-change="validate"
            phx-submit="save"
            id="domain-form"
            class="space-y-6"
          >
            <.input field={@form[:type]} type="hidden" value="domain" />
            <.input
              field={@form[:name]}
              type="text"
              label="Domain name"
              placeholder="example.com"
              required
            />
            <div class="grid grid-cols-2 gap-4 pt-4">
              <button type="submit" class="btn-line-filled justify-center py-2.5 text-xs">
                Add domain
              </button>
              <.link patch={~p"/domains"} class="btn-line justify-center py-2.5 text-xs">
                Cancel
              </.link>
            </div>
          </.form>
        <% :import -> %>
          <p class="text-sm font-normal text-neutral-400 mb-8">Apex domains only, one per line.</p>
          <%= if @import_results do %>
            <div class="p-6 bg-neutral-50 border border-neutral-200 text-sm font-normal mb-8 dark:bg-neutral-800 dark:border-neutral-700">
              Added: {length(@import_results.added)} | Skipped: {length(@import_results.skipped)} |
              Ignored: {length(@import_results.ignored)}
            </div>
            <button
              phx-click="close_modal"
              class="btn-line-filled w-full justify-center py-2.5 text-xs"
            >
              Done
            </button>
          <% else %>
            <.form
              for={%{}}
              as={:import}
              phx-submit="import"
              id="import-paste-form"
              class="space-y-6"
            >
              <textarea
                name="import[domains]"
                rows="10"
                class="w-full p-4 border border-neutral-200 bg-transparent text-sm font-normal font-mono resize-none focus:outline-none focus:border-neutral-900 dark:border-neutral-700 dark:focus:border-neutral-300"
                placeholder="example.com\nexample.co.uk"
                required
              ></textarea>
              <button type="submit" class="btn-line-filled w-full justify-center py-2.5 text-xs">
                Import pasted
              </button>
            </.form>
            <.link patch={~p"/domains"} class="btn-line w-full justify-center py-2.5 text-xs mt-3">
              Cancel
            </.link>
          <% end %>
      <% end %>
    </.synergy_modal>
    """
  end

  @doc """
    Detail modal for a single security finding (`RavnerWeb.DomainLive.SecurityReport`).
  """
  attr :finding, :map, required: true

  def finding_detail_modal(assigns) do
    assigns = assign(assigns, :detail, assigns.finding.detail || %{})

    ~H"""
    <.synergy_modal
      id="finding-detail-modal"
      show={true}
      title={@finding.title}
      on_close="close_finding_detail"
      size={:xl}
    >
      <div class="space-y-5 text-xs">
        <span class={[
          "text-3xs uppercase tracking-wider px-2 py-0.5 rounded font-semibold",
          @finding.severity == "critical" && "bg-red-50 text-red-700 border border-red-200",
          @finding.severity == "high" && "bg-orange-50 text-orange-700 border border-orange-200",
          @finding.severity == "medium" && "bg-yellow-50 text-yellow-700 border border-yellow-200",
          @finding.severity == "low" && "bg-blue-50 text-blue-700 border border-blue-200",
          @finding.severity == "info" &&
            "bg-neutral-100 text-neutral-700 border border-neutral-200"
        ]}>
          {@finding.severity}
        </span>
        <%!-- Target URL / Service --%>
        <div>
          <h4 class="font-medium text-neutral-500 uppercase tracking-wider text-3xs mb-1">
            Target
          </h4>
          <div class="bg-neutral-50 border border-neutral-200 rounded p-2.5 font-mono text-2xs text-neutral-800 break-all select-all">
            {@finding.target}
          </div>
        </div>

        <%!-- Description --%>
        <%= if @detail["description"] || @detail["summary"] do %>
          <div>
            <h4 class="font-medium text-neutral-500 uppercase tracking-wider text-3xs mb-1">
              Description
            </h4>
            <p class="text-neutral-700 leading-relaxed font-normal text-sm">
              {@detail["description"] || @detail["summary"]}
            </p>
          </div>
        <% end %>

        <%!-- Remediation --%>
        <%= if @detail["remediation"] do %>
          <div class="border-l-2 border-blue-500 pl-3 py-1 bg-blue-50/40 rounded-r">
            <h4 class="font-medium text-blue-900 uppercase tracking-wider text-3xs mb-0.5">
              Recommended Remediation
            </h4>
            <p class="text-blue-950 leading-relaxed font-normal">
              {@detail["remediation"]}
            </p>
          </div>
        <% end %>

        <%!-- Evidence Snippet --%>
        <%= if @detail["evidence"] do %>
          <div>
            <h4 class="font-medium text-neutral-500 uppercase tracking-wider text-3xs mb-1">
              Observed Evidence
            </h4>
            <pre class="bg-neutral-900 text-neutral-400 dark:text-neutral-300 p-3 rounded font-mono text-2xs overflow-x-auto whitespace-pre-wrap break-all">{@detail["evidence"]}</pre>
          </div>
        <% end %>

        <%!-- CVE Specifics --%>
        <%= if @detail["cve_id"] || @detail["package"] do %>
          <div class="grid grid-cols-2 gap-3 bg-neutral-50 p-3 rounded border border-neutral-100">
            <div>
              <span class="text-neutral-400 block text-3xs uppercase">Package Ecosystem</span>
              <span class="font-mono text-neutral-800 font-medium">
                {@detail["ecosystem"]}: {@detail["package"]}
              </span>
            </div>
            <div>
              <span class="text-neutral-400 block text-3xs uppercase">Affected Version</span>
              <span class="font-mono text-neutral-800 font-medium">{@detail["version"]}</span>
            </div>
          </div>
        <% end %>

        <%!-- References --%>
        <%= if @detail["references"] && @detail["references"] != [] do %>
          <div>
            <h4 class="font-medium text-neutral-500 uppercase tracking-wider text-3xs mb-2">
              Advisories & References
            </h4>
            <ul class="space-y-1.5">
              <%= for ref_url <- @detail["references"] do %>
                <li>
                  <a
                    href={ref_url}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="text-blue-600 hover:underline font-mono text-2xs inline-flex items-center gap-1 break-all"
                  >
                    {ref_url}
                    <.icon
                      name="hero-arrow-top-right-on-square"
                      class="w-3 h-3 text-neutral-400 shrink-0"
                    />
                  </a>
                </li>
              <% end %>
            </ul>
          </div>
        <% end %>
      </div>
      <:footer>
        <button
          phx-click="close_finding_detail"
          class="btn-line text-xs"
        >
          Close
        </button>
      </:footer>
    </.synergy_modal>
    """
  end

  @doc """
    Security findings modal of `RavnerWeb.DomainLive.SecurityPostureComponent`.
  """
  attr :findings, :list, default: []
  attr :target, :any, default: nil

  def security_findings_modal(assigns) do
    ~H"""
    <.synergy_modal
      id="security-findings-modal"
      show={true}
      title="Security Findings"
      on_close="toggle_findings_modal"
      target={@target}
      size={:xl}
    >
      <%= if @findings != [] do %>
        <div class="space-y-3">
          <%= for finding <- Enum.sort_by(@findings, & &1.severity) do %>
            <div class="border border-neutral-100 rounded-lg p-4 hover:border-neutral-200 transition-colors">
              <div class="flex items-start gap-3">
                <span class={[
                  "shrink-0 w-3 h-3 rounded-full mt-1",
                  finding.severity == "critical" && "bg-red-500",
                  finding.severity == "high" && "bg-orange-500",
                  finding.severity == "medium" && "bg-yellow-500",
                  finding.severity == "low" && "bg-blue-500",
                  finding.severity not in ["critical", "high", "medium", "low"] &&
                    "bg-neutral-300"
                ]}>
                </span>
                <div class="flex-1 min-w-0">
                  <div class="flex items-center gap-2">
                    <%= if finding.detail && (finding.detail["osv_id"] || (finding.detail["cve"] && (String.starts_with?(finding.detail["cve"], "CVE-") || String.starts_with?(finding.detail["cve"], "GHSA-") || String.starts_with?(finding.detail["cve"], "BIT-")))) do %>
                      <% primary_url =
                        if finding.detail["cve"] &&
                             String.starts_with?(finding.detail["cve"], "CVE-") do
                          "https://nvd.nist.gov/vuln/detail/#{finding.detail["cve"]}"
                        else
                          "https://osv.dev/vulnerability/#{finding.detail["osv_id"] || finding.detail["cve"]}"
                        end %>
                      <a
                        href={primary_url}
                        target="_blank"
                        rel="noopener noreferrer"
                        class="font-medium text-neutral-900 hover:text-blue-600 hover:underline inline-flex items-center gap-1.5"
                        title="Open advisory in new tab"
                      >
                        {finding.title}
                        <.icon
                          name="hero-arrow-top-right-on-square"
                          class="w-3.5 h-3.5 text-neutral-400 shrink-0"
                        />
                      </a>
                    <% else %>
                      <p class="font-medium text-neutral-900">{finding.title}</p>
                    <% end %>
                    <span class={[
                      "text-3xs uppercase tracking-wide px-1.5 py-0.5 rounded-sm font-medium",
                      finding.severity == "critical" && "bg-red-50 text-red-600",
                      finding.severity == "high" && "bg-orange-50 text-orange-600",
                      finding.severity == "medium" && "bg-yellow-50 text-yellow-600",
                      finding.severity == "low" && "bg-blue-50 text-blue-600"
                    ]}>
                      {finding.severity}
                    </span>
                  </div>
                  <p class="text-sm text-neutral-500 mt-1 font-normal break-all">
                    {finding.target}
                  </p>
                  <%= if finding.detail && is_map(finding.detail) do %>
                    <% detail = finding.detail %>
                    <div class="mt-3 text-xs space-y-2">
                      <%= if detail["description"] || detail["summary"] do %>
                        <p class="text-neutral-600 leading-relaxed font-normal">
                          {detail["description"] || detail["summary"]}
                        </p>
                      <% end %>

                      <%= if detail["heat_label"] do %>
                        <div class="mt-2 flex items-center gap-1.5">
                          <span class={[
                            "inline-flex items-center gap-1 text-2xs font-medium px-2 py-0.5 rounded border",
                            detail["heat"] == "hot" &&
                              "bg-red-50 text-red-700 border-red-200",
                            detail["heat"] == "recent" &&
                              "bg-orange-50 text-orange-700 border-orange-200",
                            detail["heat"] == "historical" &&
                              "bg-neutral-100 text-neutral-700 border-neutral-200",
                            detail["heat"] == "clean" &&
                              "bg-green-50 text-green-700 border-green-200"
                          ]}>
                            <%= if detail["heat"] == "hot" do %>
                              <.icon name="hero-fire" class="w-3.5 h-3.5 text-red-600" />
                            <% end %>
                            {detail["heat_label"]}
                          </span>
                        </div>
                      <% end %>

                      <%= if detail["stealer_families"] && detail["stealer_families"] != [] do %>
                        <div class="flex flex-wrap items-center gap-1.5 mt-2">
                          <span class="text-neutral-400 font-medium text-2xs">
                            Malware Families:
                          </span>
                          <%= for family <- detail["stealer_families"] do %>
                            <span class="bg-red-50 text-red-700 border border-red-100 px-1.5 py-0.5 rounded text-2xs font-mono">
                              {family}
                            </span>
                          <% end %>
                        </div>
                      <% end %>

                      <%= if detail["targeted_urls"] && detail["targeted_urls"] != [] do %>
                        <div class="mt-2 pt-2 border-t border-neutral-100">
                          <span class="text-neutral-400 font-medium block mb-1 text-2xs">
                            Compromised Corporate Portals:
                          </span>
                          <div class="flex flex-col gap-1">
                            <%= for url <- detail["targeted_urls"] do %>
                              <span class="font-mono text-2xs text-neutral-700 truncate">
                                {url}
                              </span>
                            <% end %>
                          </div>
                        </div>
                      <% end %>

                      <%= if detail["aliases"] && detail["aliases"] != [] do %>
                        <div class="flex flex-wrap items-center gap-1.5">
                          <span class="text-neutral-400 font-medium">Aliases:</span>
                          <%= for alias_id <- detail["aliases"] do %>
                            <span class="bg-neutral-100 text-neutral-600 px-1.5 py-0.5 rounded text-2xs font-mono">
                              {alias_id}
                            </span>
                          <% end %>
                        </div>
                      <% end %>

                      <%= if detail["references"] && detail["references"] != [] do %>
                        <div class="mt-2 pt-2 border-t border-neutral-100">
                          <span class="text-neutral-400 font-medium block mb-1">
                            References & Advisories:
                          </span>
                          <div class="flex flex-col gap-1">
                            <%= for ref <- detail["references"] do %>
                              <a
                                href={ref}
                                target="_blank"
                                rel="noopener noreferrer"
                                class="text-blue-600 hover:text-blue-800 hover:underline truncate flex items-center gap-1 font-mono text-2xs"
                              >
                                <.icon
                                  name="hero-arrow-top-right-on-square"
                                  class="w-3 h-3 shrink-0"
                                />
                                {ref}
                              </a>
                            <% end %>
                          </div>
                        </div>
                      <% end %>

                      <%= if !detail["description"] && !detail["summary"] && (!detail["references"] || detail["references"] == []) do %>
                        <div class="text-neutral-400 space-y-0.5">
                          <%= for {key, value} <- Map.to_list(detail) |> Enum.take(3) do %>
                            <% display_value =
                              if is_binary(value),
                                do: String.slice(value, 0, 60),
                                else: inspect(value) %>
                            <p><span class="font-medium">{key}:</span> {display_value}</p>
                          <% end %>
                        </div>
                      <% end %>
                    </div>
                  <% end %>
                </div>
              </div>
            </div>
          <% end %>
        </div>
      <% else %>
        <div class="flex flex-col items-center justify-center py-8 text-neutral-400">
          <.icon name="hero-check-badge" class="w-8 h-8 mb-2" />
          <p class="text-sm font-normal">No findings</p>
        </div>
      <% end %>
      <:footer>
        <button
          phx-click="toggle_findings_modal"
          phx-target={@target}
          class="btn-line text-xs"
        >
          Close
        </button>
      </:footer>
    </.synergy_modal>
    """
  end

  @doc """
    Link Repository modal of `RavnerWeb.DomainLive.VcsPanel` (project repositories, browse VCS,
        manual URL and connect provider modes).
  """
  attr :domain, :map, required: true
  attr :target, :any, default: nil
  attr :modal_mode, :string, default: "manual"
  attr :project_repos, :list, default: []
  attr :primary_repo, :map, default: nil
  attr :active_vcs_list, :list, default: []
  attr :browse_provider, :string, default: "bitbucket"
  attr :vcs_search_query, :string, default: ""
  attr :vcs_loading?, :boolean, default: false
  attr :vcs_error, :any, default: nil
  attr :vcs_filtered_repos, :list, default: []
  attr :manual_form, :any, default: nil
  attr :connect_form, :any, default: nil

  def link_repo_modal(assigns) do
    ~H"""
    <.synergy_modal
      id="link-repo-modal"
      dialog_id="link-repo-dialog"
      show={true}
      title={"Link Repository to #{@domain.name}"}
      on_close="close_link_repo"
      target={@target}
      size={:lg}
    >
      <%!-- Modal Mode Tabs --%>
      <div class="flex border-b border-neutral-200 dark:border-neutral-800 mb-4 shrink-0 flex-wrap gap-y-1">
        <%= if @project_repos != [] do %>
          <button
            type="button"
            phx-click="switch_modal_mode"
            phx-target={@target}
            phx-value-mode="project"
            class={[
              "px-4 py-2 text-xs font-normal border-b-2 transition-colors flex items-center gap-1.5",
              if(@modal_mode == "project",
                do:
                  "border-neutral-900 text-neutral-900 dark:border-neutral-100 dark:text-neutral-100",
                else:
                  "border-transparent text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-300"
              )
            ]}
          >
            <.icon name="hero-folder" class="w-3.5 h-3.5" />
            Project Repositories ({length(@project_repos)})
          </button>
        <% end %>
        <%= if @active_vcs_list != [] do %>
          <button
            type="button"
            phx-click="switch_modal_mode"
            phx-target={@target}
            phx-value-mode="browse"
            class={[
              "px-4 py-2 text-xs font-normal border-b-2 transition-colors flex items-center gap-1.5",
              if(@modal_mode == "browse",
                do:
                  "border-neutral-900 text-neutral-900 dark:border-neutral-100 dark:text-neutral-100",
                else:
                  "border-transparent text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-300"
              )
            ]}
          >
            <.icon name="hero-code-bracket-square" class="w-3.5 h-3.5" />
            Browse VCS ({String.capitalize(@browse_provider)})
          </button>
        <% end %>
        <button
          type="button"
          phx-click="switch_modal_mode"
          phx-target={@target}
          phx-value-mode="manual"
          class={[
            "px-4 py-2 text-xs font-normal border-b-2 transition-colors flex items-center gap-1.5",
            if(@modal_mode == "manual",
              do: "border-neutral-900 text-neutral-900 dark:border-neutral-100 dark:text-neutral-100",
              else:
                "border-transparent text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-300"
            )
          ]}
        >
          <.icon name="hero-link" class="w-3.5 h-3.5" /> Manual URL
        </button>
        <button
          type="button"
          phx-click="switch_modal_mode"
          phx-target={@target}
          phx-value-mode="connect"
          class={[
            "px-4 py-2 text-xs font-normal border-b-2 transition-colors flex items-center gap-1.5",
            if(@modal_mode == "connect",
              do: "border-neutral-900 text-neutral-900 dark:border-neutral-100 dark:text-neutral-100",
              else:
                "border-transparent text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-300"
            )
          ]}
        >
          <.icon name="hero-cog-6-tooth" class="w-3.5 h-3.5" /> Connect Provider
        </button>
      </div>

      <%= case @modal_mode do %>
        <% "project" -> %>
          <div class="space-y-3">
            <p class="text-xs text-neutral-500">
              Select a repository already configured in this domain's assigned project to link it directly:
            </p>
            <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700 rounded">
              <%= for repo <- @project_repos do %>
                <% is_current = @primary_repo && @primary_repo.id == repo.id %>
                <div class="p-3 hover:bg-neutral-50/50 transition-colors flex items-center justify-between gap-3 dark:hover:bg-neutral-700/50">
                  <div class="min-w-0 flex-1">
                    <div class="flex items-center gap-2">
                      <span class="text-xs font-medium text-neutral-900 dark:text-neutral-100 truncate">
                        {repo.external_id || repo.url}
                      </span>
                      <span class="text-4xs uppercase tracking-wider px-1.5 py-0.5 rounded border font-mono bg-neutral-100 dark:bg-neutral-700 text-neutral-600 dark:text-neutral-300 border-neutral-200 dark:border-neutral-600">
                        {repo.provider || "git"}
                      </span>
                      <span class="text-4xs uppercase tracking-widest text-neutral-500 border border-neutral-200 px-1.5 py-0.5 dark:text-neutral-400 dark:border-neutral-700">
                        {repo.kind}
                      </span>
                    </div>
                    <%= if repo.last_commit_message do %>
                      <p class="text-2xs text-neutral-400 truncate mt-1">
                        Last commit: {repo.last_commit_message}
                      </p>
                    <% end %>
                  </div>

                  <div class="shrink-0">
                    <%= if is_current do %>
                      <span class="text-3xs text-green-700 bg-green-50 border border-green-200 px-2 py-1 rounded dark:bg-green-950 dark:text-green-300 dark:border-green-800">
                        Currently Linked
                      </span>
                    <% else %>
                      <button
                        type="button"
                        phx-click="link_project_repo"
                        phx-target={@target}
                        phx-value-repo_id={repo.id}
                        class="btn-line text-2xs py-1 px-2.5 inline-flex items-center gap-1"
                      >
                        <.icon name="hero-check" class="w-3 h-3" /> Use this repo
                      </button>
                    <% end %>
                  </div>
                </div>
              <% end %>
            </div>
          </div>
        <% "browse" -> %>
          <div class="space-y-4">
            <%!-- Search filter --%>
            <div>
              <input
                type="text"
                name="query"
                value={@vcs_search_query}
                placeholder="Search repositories by name, language, or description..."
                phx-change="search_vcs"
                phx-keyup="search_vcs"
                phx-target={@target}
                phx-debounce="200"
                class="w-full px-3 py-2 border border-neutral-200 bg-white text-xs text-neutral-900 placeholder-neutral-400 focus:outline-none focus:border-neutral-900 dark:border-neutral-700 dark:bg-neutral-800 dark:text-neutral-100 dark:placeholder-neutral-500"
              />
            </div>

            <%= if @vcs_loading? do %>
              <div class="py-12 text-center text-xs text-neutral-400 flex flex-col items-center gap-2">
                <.icon name="hero-arrow-path" class="w-5 h-5 animate-spin text-neutral-400" />
                <span>Fetching repositories from Bitbucket...</span>
              </div>
            <% else %>
              <%= if @vcs_error do %>
                <div class="p-3 text-xs text-red-700 bg-red-50 border border-red-200 dark:bg-red-950/40 dark:text-red-300 dark:border-red-900 flex items-start gap-2">
                  <.icon name="hero-exclamation-triangle" class="w-4 h-4 shrink-0 mt-0.5" />
                  <div class="flex-1">
                    <p class="font-medium">Error loading repositories</p>
                    <p class="mt-0.5">{@vcs_error}</p>
                    <button
                      type="button"
                      phx-click="switch_modal_mode"
                      phx-target={@target}
                      phx-value-mode="connect"
                      class="underline mt-1 block"
                    >
                      Update workspace credentials &rarr;
                    </button>
                  </div>
                </div>
              <% else %>
                <%= if @vcs_filtered_repos == [] do %>
                  <div class="py-10 text-center text-xs text-neutral-400">
                    <%= if @vcs_search_query != "" do %>
                      No repositories matching "{@vcs_search_query}".
                    <% else %>
                      No repositories found in Bitbucket workspace.
                    <% end %>
                  </div>
                <% else %>
                  <div class="border border-neutral-200 bg-white divide-y divide-neutral-100 dark:border-neutral-700 dark:bg-neutral-800 dark:divide-neutral-700 rounded">
                    <%= for repo <- @vcs_filtered_repos do %>
                      <% is_linked =
                        @primary_repo &&
                          (@primary_repo.url == repo.url ||
                             @primary_repo.external_id == repo.name) %>
                      <div class="p-3 hover:bg-neutral-50/50 transition-colors flex items-center justify-between gap-3 dark:hover:bg-neutral-700/50">
                        <div class="min-w-0 flex-1">
                          <div class="flex items-center gap-2">
                            <span class="text-xs font-medium text-neutral-900 dark:text-neutral-100 truncate">
                              {repo.name}
                            </span>
                            <%= if repo.is_private do %>
                              <span class="text-4xs uppercase tracking-wider px-1 py-0.2 rounded border font-mono bg-neutral-100 text-neutral-600 border-neutral-200 dark:bg-neutral-700 dark:text-neutral-300 dark:border-neutral-600">
                                private
                              </span>
                            <% else %>
                              <span class="text-4xs uppercase tracking-wider px-1 py-0.2 rounded border font-mono bg-green-50 text-green-700 border-green-200 dark:bg-green-950 dark:text-green-300 dark:border-green-800">
                                public
                              </span>
                            <% end %>
                            <%= if repo.main_language do %>
                              <span class="text-4xs text-neutral-400 font-mono">
                                {repo.main_language}
                              </span>
                            <% end %>
                          </div>
                          <%= if repo.description && repo.description != "" do %>
                            <p class="text-2xs text-neutral-400 truncate mt-0.5">
                              {repo.description}
                            </p>
                          <% end %>
                        </div>

                        <div class="shrink-0">
                          <%= if is_linked do %>
                            <span class="text-3xs text-green-700 bg-green-50 border border-green-200 px-2 py-1 rounded dark:bg-green-950 dark:text-green-300 dark:border-green-800">
                              Linked
                            </span>
                          <% else %>
                            <form
                              phx-submit="link_vcs_repo"
                              phx-target={@target}
                              class="flex items-center gap-1.5"
                            >
                              <input type="hidden" name="url" value={repo.url} />
                              <input type="hidden" name="name" value={repo.name} />
                              <input
                                type="hidden"
                                name="main_language"
                                value={repo.main_language || ""}
                              />
                              <input
                                type="hidden"
                                name="description"
                                value={repo.description || ""}
                              />
                              <input
                                type="hidden"
                                name="default_branch"
                                value={repo.default_branch || "main"}
                              />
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
                              <button
                                type="submit"
                                class="btn-line text-2xs py-1 px-2 inline-flex items-center gap-1"
                              >
                                <.icon name="hero-plus" class="w-3 h-3" /> Link
                              </button>
                            </form>
                          <% end %>
                        </div>
                      </div>
                    <% end %>
                  </div>
                <% end %>
              <% end %>
            <% end %>
          </div>
        <% "manual" -> %>
          <.form
            for={@manual_form}
            phx-submit="save_manual_repo"
            phx-target={@target}
            class="space-y-4"
          >
            <.input
              field={@manual_form[:url]}
              label="Repository URL"
              placeholder="https://bitbucket.org/workspace/repo or git@github.com:..."
              required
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
              <button type="submit" class="btn-line-filled text-xs py-2 px-4">
                Link Repository
              </button>
            </div>
          </.form>
        <% "connect" -> %>
          <div class="space-y-4">
            <.form
              for={@connect_form}
              phx-change="validate_connect"
              phx-submit="save_vcs_connection"
              phx-target={@target}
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
                    <div class="text-xs text-neutral-600 dark:text-neutral-400 bg-neutral-50 dark:bg-neutral-800/50 p-3 border border-neutral-200 dark:border-neutral-700 leading-relaxed rounded">
                      <p class="font-medium text-neutral-800 dark:text-neutral-200 mb-1">
                        Bitbucket Cloud Access Token
                      </p>
                      <p class="text-2xs">
                        Create a <em>Repository Access Token</em>
                        (single repo) or <em>Workspace Access Token</em>
                        (all repos, premium plan)
                        with <code>repository:read</code>
                        scope.
                      </p>
                    </div>

                    <.input
                      field={@connect_form[:workspace]}
                      label="Workspace Slug"
                      placeholder="e.g. my-workspace (from bitbucket.org/my-workspace)"
                      required
                    />
                    <.input
                      field={@connect_form[:token_type]}
                      type="select"
                      label="Token Scope"
                      options={[
                        {"Workspace Access Token (premium)", "workspace"},
                        {"Repository Access Token (single repo)", "repository"}
                      ]}
                    />
                    <%= if @connect_form[:token_type].value == "repository" do %>
                      <.input
                        field={@connect_form[:repo_slug]}
                        label="Repository Slug"
                        placeholder="e.g. my-repo (from bitbucket.org/workspace/my-repo)"
                        required
                      />
                    <% end %>
                    <.input
                      field={@connect_form[:token]}
                      type="password"
                      label="Access Token"
                      placeholder="Bitbucket Access Token"
                      required
                    />
                  <% "github" -> %>
                    <div class="text-xs text-neutral-600 dark:text-neutral-400 bg-neutral-50 dark:bg-neutral-800/50 p-3 border border-neutral-200 dark:border-neutral-700 leading-relaxed rounded">
                      <p class="font-medium text-neutral-800 dark:text-neutral-200 mb-1">
                        GitHub (Personal Access Token)
                      </p>
                      <p class="text-2xs">
                        Create a Personal Access Token (classic with <code>repo</code>
                        scope, or fine-grained token with Repository permissions &rarr; Contents: Read).
                        <span class="text-amber-700 dark:text-amber-400 font-medium">
                          Username is NOT needed.
                        </span>
                      </p>
                    </div>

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
                    <div class="text-xs text-neutral-600 dark:text-neutral-400 bg-neutral-50 dark:bg-neutral-800/50 p-3 border border-neutral-200 dark:border-neutral-700 leading-relaxed rounded">
                      <p class="font-medium text-neutral-800 dark:text-neutral-200 mb-1">
                        GitLab (Project, Group, or Personal Access Token)
                      </p>
                      <p class="text-2xs">
                        Create an Access Token with <code>read_api</code>
                        and <code>read_repository</code>
                        scopes.
                        Supports both gitlab.com and self-hosted instances.
                        <span class="text-amber-700 dark:text-amber-400 font-medium">
                          Username is NOT needed.
                        </span>
                      </p>
                    </div>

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

              <%= if @vcs_error do %>
                <div class="p-3 text-xs text-red-700 bg-red-50 border border-red-200 dark:bg-red-950/40 dark:text-red-300 dark:border-red-900">
                  {@vcs_error}
                </div>
              <% end %>

              <div class="flex justify-end pt-2">
                <button type="submit" class="btn-line-filled text-xs py-2 px-4">
                  Save Connection
                </button>
              </div>
            </.form>
          </div>
      <% end %>
    </.synergy_modal>
    """
  end
end
