defmodule RavnerWeb.DomainLive.ShowGovernanceTab do
  @moduledoc """
  Functional components for the Ownership & Governance tab of `RavnerWeb.DomainLive.Show`.
  """
  use RavnerWeb, :html

  attr :domain, :map, required: true
  attr :can_manage?, :boolean, required: true
  attr :brands, :list, default: []
  attr :orgs, :list, default: []
  attr :projects, :list, default: []
  attr :primary_repo, :map, default: nil
  attr :pm_person, :map, default: nil
  attr :po_person, :map, default: nil
  attr :escalation_chain, :map, required: true
  attr :serving_applications, :list, default: []
  attr :all_applications, :list, default: []
  attr :attaching_application?, :boolean, default: false

  def domain_governance_tab(assigns) do
    ~H"""
    <RavnerWeb.DS.card id="governance-assignment-card" class="p-6">
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div>
          <RavnerWeb.DS.panel_title>Domain ownership and contacts</RavnerWeb.DS.panel_title>
          <p class="mt-1 text-sm text-(--muted)">
            <%= if inherited?(@domain) do %>
              Ownership inherited from the redirect target domain.
            <% else %>
              Assign the domain to an organizational hierarchy and nominate operational leads.
            <% end %>
          </p>
        </div>
        <RavnerWeb.DS.button
          :if={@can_manage? && !inherited?(@domain)}
          id="open-contacts-modal-btn"
          size={:sm}
          phx-click="open_contacts_modal"
        >
          <.icon name="hero-user-plus" class="size-3.5" /> Assign contacts
        </RavnerWeb.DS.button>
        <RavnerWeb.DS.status_badge :if={!@can_manage?} tone={:neutral}>
          Read-only
        </RavnerWeb.DS.status_badge>
      </div>

      <%= if inherited?(@domain) do %>
        <RavnerWeb.DS.card class="mt-5 flex flex-wrap items-center gap-2 p-4 text-sm">
          <span class="text-(--muted)">Redirects to</span>
          <RavnerWeb.DS.text_link navigate={~p"/domains/#{@domain.redirect_target_domain.id}"}>
            {@domain.redirect_target_domain.name}
          </RavnerWeb.DS.text_link>
        </RavnerWeb.DS.card>

        <RavnerWeb.DS.definition_list class="mt-5">
          <:item term="Brand (inherited)">
            <%= if @domain.redirect_target_domain.brand do %>
              <RavnerWeb.DS.text_link navigate={
                ~p"/ownership/brands/#{@domain.redirect_target_domain.brand.id}"
              }>
                {@domain.redirect_target_domain.brand.display_name ||
                  @domain.redirect_target_domain.brand.name}
              </RavnerWeb.DS.text_link>
            <% else %>
              <span class="text-(--muted)">Not set</span>
            <% end %>
          </:item>
          <:item term="Organization (inherited)">
            <%= if @domain.redirect_target_domain.organization do %>
              <RavnerWeb.DS.text_link navigate={
                ~p"/ownership/organizations/#{@domain.redirect_target_domain.organization.id}"
              }>
                {@domain.redirect_target_domain.organization.display_name ||
                  @domain.redirect_target_domain.organization.name}
              </RavnerWeb.DS.text_link>
            <% else %>
              <span class="text-(--muted)">Not set</span>
            <% end %>
          </:item>
          <:item term="Project (inherited)">
            <%= if @domain.redirect_target_domain.project do %>
              <RavnerWeb.DS.text_link navigate={
                ~p"/ownership/projects/#{@domain.redirect_target_domain.project.id}"
              }>
                {@domain.redirect_target_domain.project.name}
              </RavnerWeb.DS.text_link>
            <% else %>
              <span class="text-(--muted)">Not set</span>
            <% end %>
          </:item>
        </RavnerWeb.DS.definition_list>
      <% else %>
        <% filtered_projects =
          Enum.filter(@projects, fn p ->
            !@domain.organization_id || p.organization_id == @domain.organization_id
          end) %>

        <div class="mt-6 grid gap-6 md:grid-cols-2">
          <div>
            <div class="flex items-center justify-between gap-2">
              <span class="form-label">Brand</span>
              <RavnerWeb.DS.text_link
                :if={@domain.brand_id}
                navigate={~p"/ownership/brands/#{@domain.brand_id}"}
              >
                View brand
              </RavnerWeb.DS.text_link>
            </div>
            <form phx-change="set_brand" id="brand-select-form" class="mt-1.5">
              <RavnerWeb.DS.select
                name="brand_id"
                prompt="—"
                value={@domain.brand_id}
                options={for b <- @brands, do: {b.display_name || b.name, b.id}}
                disabled={!@can_manage?}
              />
            </form>
          </div>

          <div>
            <div class="flex items-center justify-between gap-2">
              <span class="form-label">Organization</span>
              <RavnerWeb.DS.text_link
                :if={@domain.organization_id}
                navigate={~p"/ownership/organizations/#{@domain.organization_id}"}
              >
                View organization
              </RavnerWeb.DS.text_link>
            </div>
            <form phx-change="set_organization" id="org-select-form" class="mt-1.5">
              <RavnerWeb.DS.select
                name="organization_id"
                prompt="—"
                value={@domain.organization_id}
                options={
                  for o <- @orgs,
                      !@domain.brand_id || o.brand_id == @domain.brand_id,
                      do: {o.display_name || o.name, o.id}
                }
                disabled={!@can_manage?}
              />
            </form>
          </div>

          <div>
            <span class="form-label">Project</span>
            <form phx-change="set_project" id="project-select-form" class="mt-1.5">
              <RavnerWeb.DS.select
                name="project_id"
                prompt="— Unassigned —"
                value={@domain.project_id}
                options={for p <- filtered_projects, do: {project_option_label(p), p.id}}
                disabled={filtered_projects == [] || !@can_manage?}
              />
            </form>
            <p :if={filtered_projects == []} class="mt-1.5 text-xs text-(--muted)">
              No projects for the selected organization.
            </p>

            <RavnerWeb.DS.card :if={@domain.project} class="mt-3 p-4">
              <div class="flex items-center justify-between gap-2">
                <span class="text-sm font-semibold text-(--text-strong)">
                  Inherited project roles
                </span>
                <RavnerWeb.DS.text_link navigate={~p"/ownership/projects/#{@domain.project.id}"}>
                  View project
                </RavnerWeb.DS.text_link>
              </div>
              <div class="mt-3 grid grid-cols-2 gap-4 border-t border-(--border) pt-3">
                <div>
                  <span class="form-label">Project manager</span>
                  <p class="mt-1 truncate text-sm text-(--text-strong)">
                    {person_name(@domain.project.project_manager) || "Unassigned"}
                  </p>
                </div>
                <div>
                  <span class="form-label">Product owner</span>
                  <p class="mt-1 truncate text-sm text-(--text-strong)">
                    {person_name(@domain.project.product_owner) || "Unassigned"}
                  </p>
                </div>
              </div>
            </RavnerWeb.DS.card>
          </div>

          <div>
            <span class="form-label">Repository</span>
            <div class="mt-1.5 flex items-center justify-between gap-3">
              <div class="min-w-0 text-sm">
                <%= cond do %>
                  <% @primary_repo -> %>
                    <a
                      href={@primary_repo.url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="inline-flex items-center gap-1.5 truncate text-(--text-strong) hover:underline"
                    >
                      <RavnerWeb.DS.tag>{@primary_repo.provider || "git"}</RavnerWeb.DS.tag>
                      <span class="truncate">{@primary_repo.external_id || @primary_repo.url}</span>
                    </a>
                  <% @domain.repository_url -> %>
                    <a
                      href={@domain.repository_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="inline-flex items-center gap-1 truncate text-(--text-strong) hover:underline"
                    >
                      {@domain.repository_url}
                    </a>
                  <% true -> %>
                    <span class="text-(--muted)">Not linked</span>
                <% end %>
              </div>
              <RavnerWeb.DS.button :if={@can_manage?} size={:xs} phx-click="open_link_repo">
                {if @primary_repo || @domain.repository_url, do: "Change", else: "Link"}
              </RavnerWeb.DS.button>
            </div>
          </div>

          <div id="pm-contact-detail">
            <div class="flex items-center justify-between gap-2">
              <span class="form-label">Project manager (PM)</span>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                id="assign-pm-btn"
                size={:xs}
                phx-click="open_contacts_modal"
                phx-value-focus="pm"
              >
                {if @domain.pm_email, do: "Change", else: "Assign"}
              </RavnerWeb.DS.button>
            </div>
            <div class="mt-1.5">
              <.contact person={@pm_person} email={@domain.pm_email} />
            </div>
          </div>

          <div id="po-contact-detail">
            <div class="flex items-center justify-between gap-2">
              <span class="form-label">Product owner (PO)</span>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                id="assign-po-btn"
                size={:xs}
                phx-click="open_contacts_modal"
                phx-value-focus="po"
              >
                {if @domain.po_email, do: "Change", else: "Assign"}
              </RavnerWeb.DS.button>
            </div>
            <div class="mt-1.5">
              <.contact person={@po_person} email={@domain.po_email} />
            </div>
          </div>
        </div>
      <% end %>
    </RavnerWeb.DS.card>

    <RavnerWeb.DS.card id="governance-escalation-chain" class="mt-6 p-6">
      <div class="flex flex-wrap items-start justify-between gap-3">
        <RavnerWeb.DS.panel_title>Governance escalation hierarchy</RavnerWeb.DS.panel_title>
        <RavnerWeb.DS.tag>Three tiers</RavnerWeb.DS.tag>
      </div>
      <p class="mt-1 text-sm text-(--muted)">
        Escalation runs from the operational project team, to company management, to the executive brand owner.
      </p>

      <div class="mt-5 grid gap-4 md:grid-cols-3">
        <RavnerWeb.DS.card id="escalation-tier-1" class="flex flex-col gap-4 p-4">
          <div>
            <RavnerWeb.DS.tag>L1 · Operational</RavnerWeb.DS.tag>
            <p class="mt-3 truncate text-sm font-semibold text-(--text-strong)">
              {if @escalation_chain.level_1_project.project,
                do: @escalation_chain.level_1_project.project.name,
                else: "No project"}
            </p>
          </div>
          <div>
            <span class="form-label">Project manager</span>
            <div class="mt-1.5">
              <.contact
                person={@escalation_chain.level_1_project.pm_person}
                email={@escalation_chain.level_1_project.pm_email}
                inherited?={@escalation_chain.level_1_project.pm_inherited?}
              />
            </div>
          </div>
          <div>
            <span class="form-label">Product owner</span>
            <div class="mt-1.5">
              <.contact
                person={@escalation_chain.level_1_project.po_person}
                email={@escalation_chain.level_1_project.po_email}
                inherited?={@escalation_chain.level_1_project.po_inherited?}
              />
            </div>
          </div>
        </RavnerWeb.DS.card>

        <RavnerWeb.DS.card id="escalation-tier-2" class="flex flex-col justify-between gap-4 p-4">
          <div>
            <RavnerWeb.DS.tag>L2 · Company</RavnerWeb.DS.tag>
            <p class="mt-3 truncate text-sm font-semibold text-(--text-strong)">
              <%= if @escalation_chain.level_2_organization.organization do %>
                <RavnerWeb.DS.text_link navigate={
                  ~p"/ownership/organizations/#{@escalation_chain.level_2_organization.organization.id}"
                }>
                  {@escalation_chain.level_2_organization.organization.display_name ||
                    @escalation_chain.level_2_organization.organization.name}
                </RavnerWeb.DS.text_link>
              <% else %>
                <span class="font-normal text-(--muted)">No organization</span>
              <% end %>
            </p>
          </div>
          <div>
            <span class="form-label">Company manager</span>
            <div class="mt-1.5">
              <.contact
                person={@escalation_chain.level_2_organization.manager}
                email={
                  @escalation_chain.level_2_organization.manager &&
                    @escalation_chain.level_2_organization.manager.email
                }
                link?={true}
              />
            </div>
          </div>
          <RavnerWeb.DS.text_link
            :if={@escalation_chain.level_2_organization.organization}
            navigate={
              ~p"/ownership/organizations/#{@escalation_chain.level_2_organization.organization.id}"
            }
          >
            {if @escalation_chain.level_2_organization.manager,
              do: "Change in company",
              else: "Assign company manager"}
          </RavnerWeb.DS.text_link>
        </RavnerWeb.DS.card>

        <RavnerWeb.DS.card id="escalation-tier-3" class="flex flex-col justify-between gap-4 p-4">
          <div>
            <RavnerWeb.DS.tag>L3 · Brand</RavnerWeb.DS.tag>
            <p class="mt-3 truncate text-sm font-semibold text-(--text-strong)">
              <%= if @escalation_chain.level_3_brand.brand do %>
                <RavnerWeb.DS.text_link navigate={
                  ~p"/ownership/brands/#{@escalation_chain.level_3_brand.brand.id}"
                }>
                  {@escalation_chain.level_3_brand.brand.display_name ||
                    @escalation_chain.level_3_brand.brand.name}
                </RavnerWeb.DS.text_link>
              <% else %>
                <span class="font-normal text-(--muted)">No brand</span>
              <% end %>
            </p>
          </div>
          <div>
            <span class="form-label">Brand manager</span>
            <div class="mt-1.5">
              <.contact
                person={@escalation_chain.level_3_brand.brand_manager}
                email={
                  @escalation_chain.level_3_brand.brand_manager &&
                    @escalation_chain.level_3_brand.brand_manager.email
                }
                link?={true}
              />
            </div>
          </div>
          <RavnerWeb.DS.text_link
            :if={@escalation_chain.level_3_brand.brand}
            navigate={~p"/ownership/brands/#{@escalation_chain.level_3_brand.brand.id}"}
          >
            {if @escalation_chain.level_3_brand.brand_manager,
              do: "Change in brand",
              else: "Assign brand manager"}
          </RavnerWeb.DS.text_link>
        </RavnerWeb.DS.card>
      </div>
    </RavnerWeb.DS.card>

    <RavnerWeb.DS.card id="domain-serving-applications-card" class="mt-6 p-6">
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div>
          <RavnerWeb.DS.panel_title>
            Serving applications ({length(@serving_applications)})
          </RavnerWeb.DS.panel_title>
          <p class="mt-1 text-sm text-(--muted)">
            Applications, CMS backends, APIs and web components serving routes on {@domain.name}.
          </p>
        </div>
        <RavnerWeb.DS.button
          :if={@can_manage?}
          id="btn-open-attach-domain-app"
          variant={:primary}
          size={:xs}
          phx-click="open_attach_application"
        >
          <.icon name="hero-plus" class="size-3.5" /> Attach application
        </RavnerWeb.DS.button>
      </div>

      <%= if @serving_applications == [] do %>
        <RavnerWeb.DS.empty_block title="No applications mounted on this domain yet." class="mt-5">
          Attach an application to route traffic through this domain.
        </RavnerWeb.DS.empty_block>
      <% else %>
        <div id="domain-serving-applications-list" class="mt-5 flex flex-col gap-3">
          <RavnerWeb.DS.card
            :for={%{mount: mount, upstream_deps: upstream_deps} <- @serving_applications}
            id={"domain-app-mount-#{mount.id}"}
            class="flex flex-col gap-3 p-4"
          >
            <div class="flex flex-wrap items-start justify-between gap-3">
              <div class="flex flex-wrap items-center gap-2">
                <RavnerWeb.DS.text_link
                  navigate={~p"/ownership/applications/#{mount.application.id}"}
                  class="font-semibold"
                >
                  {mount.application.name}
                </RavnerWeb.DS.text_link>
                <RavnerWeb.DS.tag>{mount.mount_path}</RavnerWeb.DS.tag>
                <RavnerWeb.DS.tag tone="active">{mount.role}</RavnerWeb.DS.tag>
                <RavnerWeb.DS.status_badge tone={custody_tone(mount.application.code_custody)}>
                  Code: {mount.application.code_custody || "internal"}
                </RavnerWeb.DS.status_badge>
                <RavnerWeb.DS.status_badge tone={docs_tone(mount.application.documentation_status)}>
                  Docs: {mount.application.documentation_status || "undocumented"}
                </RavnerWeb.DS.status_badge>
              </div>
              <RavnerWeb.DS.button
                :if={@can_manage?}
                id={"btn-detach-domain-app-#{mount.id}"}
                size={:xs}
                phx-click="detach_domain_application"
                phx-value-application_id={mount.application.id}
                phx-value-mount_path={mount.mount_path}
              >
                Detach
              </RavnerWeb.DS.button>
            </div>

            <div
              :if={(mount.application.documentation_links || []) != []}
              class="flex flex-wrap items-center gap-3 text-sm"
            >
              <span class="text-(--muted)">Docs</span>
              <RavnerWeb.DS.text_link
                :for={link <- mount.application.documentation_links}
                href={link.url}
                target="_blank"
                rel="noopener noreferrer"
              >
                {link.title}
              </RavnerWeb.DS.text_link>
            </div>

            <div :if={upstream_deps != []} class="flex flex-wrap items-center gap-3 text-sm">
              <span class="text-(--muted)">Depends on</span>
              <RavnerWeb.DS.text_link
                :for={dep <- upstream_deps}
                navigate={~p"/ownership/applications/#{dep.target_application.id}"}
              >
                {dep.target_application.name}
                <span class="text-(--muted)">({dep.dependency_type})</span>
              </RavnerWeb.DS.text_link>
            </div>
          </RavnerWeb.DS.card>
        </div>
      <% end %>
    </RavnerWeb.DS.card>

    <.synergy_modal
      :if={@attaching_application?}
      id="modal-attach-domain-app"
      show={true}
      title="Attach serving application"
      subtitle={"Mount an application, backend proxy or web component on #{@domain.name}."}
      on_close="close_attach_application"
    >
      <form id="form-attach-domain-app" phx-submit="attach_domain_application" class="space-y-4">
        <RavnerWeb.DS.select
          name="application_id"
          label="Application"
          value={nil}
          options={for app <- @all_applications, do: {"#{app.name} (#{app.app_type})", app.id}}
          required
        />

        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="form-label" for="attach-mount-path">Mount path</label>
            <input
              id="attach-mount-path"
              type="text"
              name="mount_path"
              value="/"
              placeholder="/, /shop, /api, /locator"
              class="input-line mt-1.5 w-full font-mono"
            />
          </div>
          <RavnerWeb.DS.select
            name="role"
            label="Role"
            value="primary"
            options={[
              {"Primary app", "primary"},
              {"Path proxy / subpath", "path_proxy"},
              {"Web component / widget", "webcomponent"},
              {"API backend", "api"},
              {"Other", "other"}
            ]}
          />
        </div>

        <div class="flex justify-end gap-2 pt-2">
          <RavnerWeb.DS.button type="button" phx-click="close_attach_application">
            Cancel
          </RavnerWeb.DS.button>
          <RavnerWeb.DS.button type="submit" variant={:primary} id="btn-submit-attach-domain-app">
            Attach application
          </RavnerWeb.DS.button>
        </div>
      </form>
    </.synergy_modal>
    """
  end

  attr :person, :map, default: nil
  attr :email, :string, default: nil
  attr :inherited?, :boolean, default: false
  attr :link?, :boolean, default: false

  defp contact(%{person: nil, email: nil} = assigns) do
    ~H"""
    <span class="text-sm text-(--muted)">Unassigned</span>
    """
  end

  defp contact(%{person: nil} = assigns) do
    ~H"""
    <a href={"mailto:#{@email}"} class="truncate text-sm text-(--text-strong) hover:underline">
      {@email}
    </a>
    """
  end

  defp contact(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center gap-2">
      <RavnerWeb.DS.person_row
        initials={RavnerWeb.DS.initials(@person.first_name, @person.last_name)}
        name={person_name(@person)}
        navigate={if @link?, do: ~p"/ownership/people/#{@person.id}"}
      >
        <:trailing :if={@inherited?}>
          <RavnerWeb.DS.tag>From project</RavnerWeb.DS.tag>
        </:trailing>
      </RavnerWeb.DS.person_row>
      <a
        :if={@email}
        href={"mailto:#{@email}"}
        title={@email}
        class="text-sm text-(--muted) hover:text-(--text-strong)"
      >
        <.icon name="hero-envelope" class="size-3.5" />
      </a>
    </div>
    """
  end

  defp inherited?(domain) do
    domain.lifecycle_state == :redirect_internal && domain.redirect_target_domain != nil
  end

  defp person_name(nil), do: nil
  defp person_name(person), do: "#{person.first_name} #{person.last_name}"

  defp project_option_label(p) do
    managers =
      [
        p.project_manager && "PM: #{person_name(p.project_manager)}",
        p.product_owner && "PO: #{person_name(p.product_owner)}"
      ]
      |> Enum.reject(&is_nil/1)

    case managers do
      [] -> p.name
      list -> "#{p.name} (#{Enum.join(list, " · ")})"
    end
  end

  defp custody_tone("agency"), do: :warning
  defp custody_tone(_), do: :neutral

  defp docs_tone("documented"), do: :success
  defp docs_tone("partial"), do: :warning
  defp docs_tone(_), do: :danger
end
