defmodule RavnerWeb.Components.BrandModals do
  @moduledoc """
    Overlays for the brand show view, built on `<.synergy_modal>`.
  """
  use RavnerWeb, :html

  @doc """
    Brand manager assignment: quick search, pick list and a fallback select form.
  """
  attr :assigning_manager?, :boolean, required: true
  attr :brand, :map, required: true
  attr :filtered_people, :list, required: true
  attr :people_options, :list, required: true
  attr :people_search_query, :string, required: true

  def assign_manager_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@assigning_manager?}
      id="assign-brand-manager-modal"
      show={true}
      title="Assign Brand Manager"
      subtitle={"Designate the central authority for oversight and escalations for #{@brand.display_name || @brand.name}."}
      on_close="close_assign_manager"
      size={:md}
    >
      <div class="space-y-4">
        <%!-- Quick Search --%>
        <div>
          <label class="block text-xs font-medium text-(--muted) mb-1.5">
            Find Candidate
          </label>
          <div class="relative">
            <.icon
              name="hero-magnifying-glass"
              class="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-(--muted)"
            />
            <input
              type="text"
              name="query"
              value={@people_search_query}
              placeholder="Search by name, title, or email..."
              phx-change="search_people"
              phx-keyup="search_people"
              class="w-full pl-9 pr-3 py-2 border border-(--border) bg-(--surface) text-xs text-(--text-strong) placeholder:text-(--muted) focus:outline-none focus:border-(--border-strong)"
            />
          </div>
        </div>

        <%!-- Quick Pick List --%>
        <div class="max-h-48 overflow-y-auto border border-(--border) divide-y divide-(--border) rounded-md">
          <%= if @filtered_people == [] do %>
            <div class="py-6 text-center text-xs text-(--muted)">
              No matching candidates found.
            </div>
          <% else %>
            <%= for person <- @filtered_people do %>
              <div class={[
                "flex items-center justify-between p-2.5 transition-colors",
                if(@brand.brand_manager_id == person.id,
                  do: "bg-(--info-soft)/50",
                  else: "hover:bg-(--surface-muted)"
                )
              ]}>
                <div class="flex items-center gap-2.5 min-w-0">
                  <div class="w-7 h-7 rounded-full bg-(--surface-muted) text-(--text) text-xs font-medium flex items-center justify-center shrink-0">
                    {String.first(person.first_name || "")}{String.first(person.last_name || "")}
                  </div>
                  <div class="min-w-0">
                    <div class="text-xs font-medium text-(--text-strong) truncate">
                      {person.first_name} {person.last_name}
                      <%= if @brand.brand_manager_id == person.id do %>
                        <span class="text-4xs text-(--info) font-normal ml-1">
                          (Current)
                        </span>
                      <% end %>
                    </div>
                    <div class="text-2xs text-(--muted) truncate">
                      {person.title || person.email || "No details"}
                    </div>
                  </div>
                </div>
                <button
                  type="button"
                  phx-click="assign_brand_manager"
                  phx-value-manager_id={person.id}
                  class={[
                    "text-xs px-2.5 py-1 rounded-md border transition-colors shrink-0",
                    if(@brand.brand_manager_id == person.id,
                      do: "border-(--info) text-(--info) bg-(--info-soft)",
                      else: "border-(--border) hover:border-(--border-strong) text-(--text)"
                    )
                  ]}
                >
                  {if @brand.brand_manager_id == person.id, do: "Selected", else: "Select"}
                </button>
              </div>
            <% end %>
          <% end %>
        </div>

        <%!-- Fallback standard form with select (supports testing & unassigning) --%>
        <form
          phx-submit="assign_brand_manager"
          class="space-y-4 pt-2 border-t border-(--border)"
        >
          <div>
            <label class="block text-xs font-medium text-(--muted) mb-1.5">
              Or select from dropdown
            </label>
            <select
              name="manager_id"
              id="brand-manager-select"
              class="w-full px-3 py-2 border border-(--border) bg-(--surface) text-sm text-(--text-strong) focus:outline-none focus:border-(--border-strong)"
            >
              <option value="">-- None (Unassign Manager) --</option>
              <%= for person <- @people_options do %>
                <option
                  value={person.id}
                  selected={@brand.brand_manager_id == person.id}
                >
                  {person.first_name} {person.last_name} ({person.email || "no email"})
                </option>
              <% end %>
            </select>
            <p class="text-2xs text-(--muted) mt-1.5 flex items-center justify-between">
              <span>Need someone not in the list?</span>
              <.link
                navigate={~p"/admin/people/new"}
                class="text-(--text) underline hover:text-(--text-strong)"
              >
                + Create new person
              </.link>
            </p>
          </div>

          <div class="flex items-center justify-end gap-3 pt-3 border-t border-(--border)">
            <button
              type="button"
              phx-click="close_assign_manager"
              class="btn-line text-xs py-2 px-4"
            >
              Cancel
            </button>
            <button
              type="submit"
              id="save-brand-manager-btn"
              class="btn-line-filled text-xs py-2 px-4"
            >
              Save Brand Manager
            </button>
          </div>
        </form>
      </div>
    </.synergy_modal>
    """
  end

  @doc """
    Invite an Organization Manager for a company in the brand; shows the generated link once created.
  """
  attr :inviting_manager?, :boolean, required: true
  attr :generated_invite_link, :string, default: nil
  attr :invite_form, :any, required: true
  attr :all_organizations, :list, required: true

  def invite_manager_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@inviting_manager?}
      id="invite-company-manager-modal"
      show={true}
      title="Invite Company Manager"
      subtitle="Send an invitation to appoint an Organization Manager for a company in this brand."
      on_close="close_invite_manager"
      size={:md}
    >
      <%= if @generated_invite_link do %>
        <div class="mb-4 p-4 border border-(--success) bg-(--success-soft)">
          <p class="text-xs font-medium text-(--success) mb-2">
            Invitation link created successfully!
          </p>
          <input
            type="text"
            id="generated-invite-url"
            value={@generated_invite_link}
            readonly
            class="w-full text-xs font-mono px-3 py-2 border border-(--success) bg-(--surface) rounded-md select-all"
          />
        </div>
        <div class="flex justify-end pt-2">
          <button
            type="button"
            phx-click="close_invite_manager"
            class="btn-line text-xs py-2 px-4"
          >
            Done
          </button>
        </div>
      <% else %>
        <.form
          for={@invite_form}
          id="invite-manager-form"
          phx-submit="send_manager_invite"
          class="space-y-4"
        >
          <.input
            field={@invite_form[:email]}
            type="email"
            label="Email Address"
            required
            placeholder="manager@company.com"
          />
          <.input
            field={@invite_form[:name]}
            type="text"
            label="Full Name (Optional)"
            placeholder="Jane Doe"
          />
          <.input
            field={@invite_form[:organization_id]}
            type="select"
            label="Assign to Company / Organization"
            prompt="Select organization"
            options={
              Enum.map(@all_organizations, fn org ->
                {org.display_name || org.name, org.id}
              end)
            }
          />
          <div class="flex justify-end gap-3 pt-4 border-t border-(--border)">
            <button
              type="button"
              phx-click="close_invite_manager"
              class="btn-line text-xs py-2 px-4"
            >
              Cancel
            </button>
            <button
              type="submit"
              class="btn-line-filled text-xs py-2 px-4 bg-(--success-soft) hover:bg-(--success-soft) text-(--on-accent)"
            >
              Send Invitation
            </button>
          </div>
        </.form>
      <% end %>
    </.synergy_modal>
    """
  end
end
