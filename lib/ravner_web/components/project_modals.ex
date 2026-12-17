defmodule RavnerWeb.Components.ProjectModals do
  @moduledoc """
  Synergy modal components backing `RavnerWeb.OwnershipLive.ProjectShow`:

  - `create_app_modal/1`
  - `repo_vulnerabilities_modal/1`
  - `assign_domain_modal/1`

  The Link Repository modal is shared with `RavnerWeb.AdminLive.Repositories` and
  lives in `RavnerWeb.Components.RepositoryModals.link_repo_modal/1`.
  """

  use RavnerWeb, :html

  import RavnerWeb.DomainComponents, only: [format_relative_timestamp: 1]

  @doc "Renders the Add Application to Project modal."
  attr :creating_app?, :boolean, required: true
  attr :project, :map, required: true
  attr :app_form, :any, required: true
  attr :hosting_environments, :list, required: true

  def create_app_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@creating_app?}
      id="create-app-modal"
      dialog_id="create-app-dialog"
      show={true}
      title={"Add Application to #{@project.name}"}
      on_close="close_create_app"
      size={:md}
    >
      <.form
        for={@app_form}
        phx-submit="save_app"
        id="project-create-app-form"
        class="space-y-4"
      >
        <div>
          <label class="block text-xs text-(--muted) mb-1">
            Application Name
          </label>
          <.input
            field={@app_form[:name]}
            placeholder="e.g. Public Storefront, Checkout API"
            required
            class="w-full text-sm"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs text-(--muted) mb-1">
              Type
            </label>
            <.input
              field={@app_form[:app_type]}
              type="select"
              options={[
                {"Storefront", "storefront"},
                {"Website", "website"},
                {"API / Backend", "api"},
                {"CMS", "cms"},
                {"CRM", "crm"},
                {"PIM", "pim"},
                {"ERP", "erp"},
                {"Portal", "portal"},
                {"Integration Hub", "integration_hub"}
              ]}
              class="w-full text-sm"
            />
          </div>
          <div>
            <label class="block text-xs text-(--muted) mb-1">
              Criticality
            </label>
            <.input
              field={@app_form[:criticality]}
              type="select"
              options={[
                {"Mission Critical", "mission_critical"},
                {"Tier 1", "tier_1"},
                {"Tier 2", "tier_2"},
                {"Operational", "operational"},
                {"Low", "low"}
              ]}
              class="w-full text-sm"
            />
          </div>
        </div>

        <div>
          <label class="block text-xs text-(--muted) mb-1">
            Hosting Environment
          </label>
          <.input
            field={@app_form[:hosting_environment_id]}
            type="select"
            prompt="Select Hosting Node..."
            options={
              Enum.map(
                @hosting_environments,
                &{"#{&1.name} (#{to_string(&1.provider)})", &1.id}
              )
            }
            class="w-full text-sm"
          />
        </div>

        <div>
          <label class="block text-xs text-(--muted) mb-1">
            Description
          </label>
          <.input
            field={@app_form[:description]}
            type="textarea"
            placeholder="Workload purpose and architectural role..."
            class="w-full text-sm"
          />
        </div>

        <div class="flex items-center justify-end gap-3 pt-4 border-t border-(--border)">
          <.synergy_button type="button" variant={:ghost} phx-click="close_create_app">
            Cancel
          </.synergy_button>
          <.synergy_button type="submit" variant={:filled}>
            Create Application
          </.synergy_button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc "Renders the repository vulnerability inspection modal (OSV SCA findings)."
  attr :viewing_repo_vulnerabilities, :map, default: nil

  def repo_vulnerabilities_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@viewing_repo_vulnerabilities}
      id="repo-vulnerabilities-modal"
      dialog_id="repo-vulnerabilities-dialog"
      show={true}
      title={
        @viewing_repo_vulnerabilities.repository.external_id ||
          @viewing_repo_vulnerabilities.repository.url
      }
      subtitle="Software Composition Analysis (SCA) findings via Google OSV.dev"
      on_close="close_repo_vulnerabilities"
      size={:xl}
    >
      <%!-- Vulnerability Counters Bar --%>
      <div class="grid grid-cols-4 gap-2 mb-4">
        <div class="p-2.5 rounded-md border border-(--danger) bg-(--danger-soft) text-center">
          <div class="text-xs font-semibold text-(--danger)">
            Critical
          </div>
          <div class="text-lg font-semibold text-(--danger) font-mono">
            {@viewing_repo_vulnerabilities.repository.critical_vuln_count}
          </div>
        </div>
        <div class="p-2.5 rounded-md border border-(--warning) bg-(--warning-soft) text-center">
          <div class="text-xs font-semibold text-(--warning)">
            High
          </div>
          <div class="text-lg font-semibold text-(--warning) font-mono">
            {@viewing_repo_vulnerabilities.repository.high_vuln_count}
          </div>
        </div>
        <div class="p-2.5 rounded-md border border-(--warning) bg-(--warning-soft) text-center">
          <div class="text-xs font-semibold text-(--warning)">
            Medium
          </div>
          <div class="text-lg font-semibold text-(--warning) font-mono">
            {@viewing_repo_vulnerabilities.repository.medium_vuln_count}
          </div>
        </div>
        <div class="p-2.5 rounded-md border border-(--border) bg-(--surface-muted) text-center">
          <div class="text-xs text-(--muted)">Low / Info</div>
          <div class="text-lg font-semibold text-(--text) font-mono">
            {@viewing_repo_vulnerabilities.repository.low_vuln_count}
          </div>
        </div>
      </div>

      <%!-- Vulnerabilities List --%>
      <div class="divide-y divide-(--border)">
        <%= if @viewing_repo_vulnerabilities.vulnerabilities == [] do %>
          <div class="py-12 text-center text-(--muted) text-xs font-normal">
            <.icon name="hero-shield-check" class="w-8 h-8 text-(--success) mx-auto mb-2" />
            No known vulnerabilities detected for this repository.
          </div>
        <% else %>
          <%= for v <- @viewing_repo_vulnerabilities.vulnerabilities do %>
            <div class="py-3.5 space-y-1.5">
              <div class="flex items-center justify-between gap-2 flex-wrap">
                <div class="flex items-center gap-2">
                  <.synergy_badge tone={severity_tone(v.severity)} class="font-semibold">
                    {v.severity}
                  </.synergy_badge>
                  <.synergy_badge
                    :if={v.policy_decision}
                    tone={decision_tone(v)}
                    class="font-semibold"
                    title={decision_title(v)}
                  >
                    {decision_label(v)}
                  </.synergy_badge>
                  <a
                    href={"https://osv.dev/vulnerability/#{v.osv_id || v.cve_id}"}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="text-xs font-mono font-semibold text-(--info) hover:underline inline-flex items-center gap-1"
                  >
                    {v.cve_id}
                    <.icon name="hero-arrow-top-right-on-square" class="w-3 h-3" />
                  </a>
                </div>

                <div class="flex items-center gap-2 text-xs">
                  <span class="font-mono text-(--text) font-medium">
                    {v.package_name} <span class="text-(--muted)">v{v.package_version}</span>
                  </span>
                  <span class="text-xs px-1.5 py-0.5 rounded-md bg-(--surface-muted) font-mono text-(--text)">
                    {v.ecosystem}
                  </span>
                  <span :if={v.manifest_file} class="text-xs text-(--muted) font-mono">
                    via {v.manifest_file}
                  </span>
                </div>
              </div>

              <p class="text-xs text-(--text) leading-relaxed font-normal">
                {v.summary}
              </p>

              <p :if={v.policy_decision && v.decision_reasons != []} class="text-2xs text-(--muted)">
                {Enum.join(v.decision_reasons, "; ")}
              </p>

              <div
                :if={v.fixed_version}
                class="text-2xs text-(--success) font-mono flex items-center gap-1"
              >
                <.icon name="hero-check-circle" class="w-3.5 h-3.5" />
                <span>Fixed in: <strong>{v.fixed_version}</strong></span>
              </div>
            </div>
          <% end %>
        <% end %>
      </div>

      <:footer>
        <div class="flex-1 text-2xs text-(--muted) font-normal">
          <%= if @viewing_repo_vulnerabilities.repository.last_scanned_at do %>
            Last scanned {format_relative_timestamp(
              @viewing_repo_vulnerabilities.repository.last_scanned_at
            )}
          <% end %>
        </div>
        <.synergy_button
          phx-click="scan_repo"
          phx-value-id={@viewing_repo_vulnerabilities.repository.id}
          icon="hero-arrow-path"
        >
          Rescan Now
        </.synergy_button>
        <.synergy_button
          id="close-repo-vulns-modal-btn"
          variant={:filled}
          phx-click="close_repo_vulnerabilities"
        >
          Close
        </.synergy_button>
      </:footer>
    </.synergy_modal>
    """
  end

  @doc "Renders the Assign Domain to Project modal with searchable domain candidates."
  attr :assigning_domain?, :boolean, required: true
  attr :project, :map, required: true
  attr :candidate_domains, :list, required: true
  attr :domain_search_query, :string, required: true

  def assign_domain_modal(assigns) do
    ~H"""
    <.synergy_modal
      id="assign-domain-modal"
      dialog_id="assign-domain-dialog"
      show={@assigning_domain?}
      title={"Assign Domain to #{@project.name}"}
      subtitle="Assigned domains inherit project leadership (PM & PO) and governance policies."
      on_close="close_assign_domain"
      size={:md}
    >
      <%!-- Search Input --%>
      <form phx-change="search_candidate_domains" phx-submit="search_candidate_domains" class="mb-4">
        <div class="relative">
          <.icon
            name="hero-magnifying-glass"
            class="w-4 h-4 text-(--muted) absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none"
          />
          <input
            type="text"
            name="query"
            value={@domain_search_query}
            placeholder="Search domain by name..."
            autocomplete="off"
            phx-debounce="250"
            class="w-full text-xs pl-9 pr-3 py-2 border border-(--border) bg-(--surface-muted) text-(--text-strong) rounded-md focus:outline-hidden focus:border-(--border-strong)"
          />
        </div>
      </form>

      <%!-- Candidates List --%>
      <div class="border border-(--border) divide-y divide-(--border)">
        <%= if @candidate_domains == [] do %>
          <div class="py-12 text-center text-xs text-(--muted)">
            <%= if @domain_search_query != "" do %>
              No domains matching "{@domain_search_query}" found.
            <% else %>
              No available domains found to assign.
            <% end %>
          </div>
        <% else %>
          <%= for candidate <- @candidate_domains do %>
            <div class="flex items-center justify-between p-3 hover:bg-(--surface-muted) transition-colors">
              <div class="min-w-0 pr-3">
                <div class="text-xs font-medium text-(--text-strong) truncate">
                  {candidate.name}
                </div>
                <%= if candidate.project_id do %>
                  <div class="text-xs text-(--warning) mt-0.5">
                    Currently assigned to another project (will be reassigned)
                  </div>
                <% else %>
                  <div class="text-xs text-(--muted) mt-0.5">
                    Unassigned domain
                  </div>
                <% end %>
              </div>
              <.synergy_button
                phx-click="assign_domain"
                phx-value-domain_id={candidate.id}
                icon="hero-plus"
              >
                Assign
              </.synergy_button>
            </div>
          <% end %>
        <% end %>
      </div>

      <:footer>
        <.synergy_button phx-click="close_assign_domain">
          Done
        </.synergy_button>
      </:footer>
    </.synergy_modal>
    """
  end

  # Policy outcome for a repository vulnerability. An accepted exception is shown as
  # accepted, not as a plain allow, so the risk owner stays visible.
  defp decision_label(%{accepted_risk: true}), do: "ACCEPTED"
  defp decision_label(%{policy_decision: decision}), do: decision

  defp decision_tone(%{accepted_risk: true}), do: :neutral
  defp decision_tone(%{policy_decision: "BLOCK"}), do: :danger
  defp decision_tone(%{policy_decision: "REVIEW"}), do: :warning
  defp decision_tone(_), do: :success

  defp decision_title(%{matched_rule: rule, exception_id: exception}) do
    ["rule: #{rule || "none"}", if(exception, do: "exception: #{exception}")]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
  end

  defp severity_tone(sev) do
    case String.downcase(to_string(sev || "")) do
      "critical" -> :danger
      "high" -> :warning
      "medium" -> :warning
      _ -> :neutral
    end
  end
end
