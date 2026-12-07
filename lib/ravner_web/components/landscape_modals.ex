defmodule RavnerWeb.Components.LandscapeModals do
  @moduledoc """
    Overlays for the ownership landscape view, built on `<.synergy_modal>`.
  """
  use RavnerWeb, :html

  @doc """
    Form used to register an application workload.
  """
  attr :creating_app?, :boolean, required: true
  attr :form, :any, required: true
  attr :hosting_environments, :list, default: []
  attr :projects, :list, default: []
  attr :value_streams, :list, default: []
  attr :capabilities, :list, default: []
  attr :selected_value_streams, :list, default: []
  attr :selected_capabilities, :list, default: []

  def create_app_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@creating_app?}
      id="create-app-modal"
      show={true}
      title="Register Application Workload"
      on_close="close_create_app"
      size={:md}
    >
      <.form for={@form} phx-submit="save_app" id="create-app-form" class="space-y-4">
        <div>
          <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
            Application Name
          </label>
          <.input
            field={@form[:name]}
            placeholder="e.g. B2C Storefront Web"
            required
            class="w-full text-sm"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Application Type
            </label>
            <.input
              field={@form[:app_type]}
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
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Criticality
            </label>
            <.input
              field={@form[:criticality]}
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

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Project
            </label>
            <.input
              field={@form[:project_id]}
              type="select"
              prompt="Assign to Project..."
              options={Enum.map(@projects, &{&1.name, &1.id})}
              class="w-full text-sm"
            />
          </div>
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Hosting Environment
            </label>
            <.input
              field={@form[:hosting_environment_id]}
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
        </div>

        <div>
          <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
            Description
          </label>
          <.input
            field={@form[:description]}
            type="textarea"
            placeholder="Brief architecture overview of workload..."
            class="w-full text-sm"
          />
        </div>

        <%!-- Value Streams Multi-Select --%>
        <%= if @value_streams != [] do %>
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-2">
              Value Streams
            </label>
            <div class="flex flex-wrap gap-2 max-h-24 overflow-y-auto p-2 border border-neutral-200 dark:border-neutral-700 bg-neutral-50 dark:bg-neutral-800/50 rounded">
              <%= for vs <- @value_streams do %>
                <button
                  type="button"
                  phx-click="toggle_app_value_stream"
                  phx-value-id={vs.id}
                  class={[
                    "text-3xs px-2 py-1 rounded border transition-colors",
                    if(vs.id in @selected_value_streams,
                      do:
                        "bg-blue-100 text-blue-800 border-blue-300 dark:bg-blue-900 dark:text-blue-200 dark:border-blue-700",
                      else:
                        "bg-white text-neutral-600 border-neutral-200 hover:border-neutral-400 dark:bg-neutral-800 dark:text-neutral-400 dark:border-neutral-600"
                    )
                  ]}
                >
                  {vs.name}
                  <%= if vs.id in @selected_value_streams do %>
                    <.icon name="hero-check" class="w-3 h-3 inline ml-0.5" />
                  <% end %>
                </button>
              <% end %>
            </div>
            <p class="text-3xs text-neutral-400 mt-1">
              {length(@selected_value_streams)} selected
            </p>
          </div>
        <% end %>

        <%!-- Capabilities Multi-Select --%>
        <%= if @capabilities != [] do %>
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-2">
              Business Capabilities
            </label>
            <div class="flex flex-wrap gap-2 max-h-24 overflow-y-auto p-2 border border-neutral-200 dark:border-neutral-700 bg-neutral-50 dark:bg-neutral-800/50 rounded">
              <%= for cap <- @capabilities do %>
                <button
                  type="button"
                  phx-click="toggle_app_capability"
                  phx-value-id={cap.id}
                  class={[
                    "text-3xs px-2 py-1 rounded border transition-colors",
                    if(cap.id in @selected_capabilities,
                      do:
                        "bg-emerald-100 text-emerald-800 border-emerald-300 dark:bg-emerald-900 dark:text-emerald-200 dark:border-emerald-700",
                      else:
                        "bg-white text-neutral-600 border-neutral-200 hover:border-neutral-400 dark:bg-neutral-800 dark:text-neutral-400 dark:border-neutral-600"
                    )
                  ]}
                >
                  {cap.name}
                  <%= if cap.id in @selected_capabilities do %>
                    <.icon name="hero-check" class="w-3 h-3 inline ml-0.5" />
                  <% end %>
                </button>
              <% end %>
            </div>
            <p class="text-3xs text-neutral-400 mt-1">
              {length(@selected_capabilities)} selected
            </p>
          </div>
        <% end %>

        <div class="flex items-center justify-end gap-3 pt-4 border-t border-neutral-100 dark:border-neutral-800">
          <button
            type="button"
            phx-click="close_create_app"
            class="px-4 py-2 text-xs text-neutral-600 hover:text-neutral-900"
          >
            Cancel
          </button>
          <button
            type="submit"
            class="px-4 py-2 text-xs bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900 font-medium"
          >
            Register Application
          </button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc """
    Create / edit form for a value stream.
  """
  attr :creating_value_stream?, :boolean, required: true
  attr :editing_value_stream, :any, default: nil
  attr :value_stream_form, :any, required: true
  attr :brands, :list, default: []
  attr :people, :list, default: []

  def value_stream_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@creating_value_stream? or @editing_value_stream}
      id="value-stream-modal"
      show={true}
      title={if @editing_value_stream, do: "Edit Value Stream", else: "Create Value Stream"}
      on_close="close_value_stream_modal"
      size={:md}
    >
      <.form
        for={@value_stream_form}
        phx-submit="save_value_stream"
        id="value-stream-form"
        class="space-y-4"
      >
        <div>
          <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
            Name *
          </label>
          <.input
            field={@value_stream_form[:name]}
            placeholder="e.g. Order to Cash"
            required
            class="w-full text-sm"
          />
        </div>

        <div>
          <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
            Description
          </label>
          <.input
            field={@value_stream_form[:description]}
            type="textarea"
            rows={2}
            placeholder="End-to-end business process description..."
            class="w-full text-sm"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Stage
            </label>
            <.input
              field={@value_stream_form[:stage]}
              type="select"
              options={[
                {"Active", "active"},
                {"Planning", "planning"},
                {"Deprecated", "deprecated"}
              ]}
              class="w-full text-sm"
            />
          </div>
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Criticality
            </label>
            <.input
              field={@value_stream_form[:criticality]}
              type="select"
              options={[
                {"Mission Critical", "mission_critical"},
                {"Operational", "operational"},
                {"Supporting", "supporting"}
              ]}
              class="w-full text-sm"
            />
          </div>
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Brand
            </label>
            <.input
              field={@value_stream_form[:brand_id]}
              type="select"
              prompt="Select Brand..."
              options={Enum.map(@brands, &{&1.name, &1.id})}
              class="w-full text-sm"
            />
          </div>
          <div>
            <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
              Business Owner
            </label>
            <.input
              field={@value_stream_form[:business_owner_id]}
              type="select"
              prompt="Select Owner..."
              options={Enum.map(@people, fn p -> {"#{p.first_name} #{p.last_name}", p.id} end)}
              class="w-full text-sm"
            />
          </div>
        </div>

        <div class="flex items-center justify-end gap-3 pt-4 border-t border-neutral-100 dark:border-neutral-800">
          <button
            type="button"
            phx-click="close_value_stream_modal"
            class="px-4 py-2 text-xs text-neutral-600 hover:text-neutral-900"
          >
            Cancel
          </button>
          <button
            type="submit"
            class="px-4 py-2 text-xs bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900 font-medium"
          >
            {if @editing_value_stream, do: "Save Changes", else: "Create"}
          </button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc """
    Create / edit form for a business capability.
  """
  attr :creating_capability?, :boolean, required: true
  attr :editing_capability, :any, default: nil
  attr :capability_form, :any, required: true

  def capability_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@creating_capability? or @editing_capability}
      id="capability-modal"
      show={true}
      title={if @editing_capability, do: "Edit Capability", else: "Create Capability"}
      on_close="close_capability_modal"
      size={:md}
    >
      <.form
        for={@capability_form}
        phx-submit="save_capability"
        id="capability-form"
        class="space-y-4"
      >
        <div>
          <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
            Name *
          </label>
          <.input
            field={@capability_form[:name]}
            placeholder="e.g. Payment Processing"
            required
            class="w-full text-sm"
          />
        </div>

        <div>
          <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
            Category
          </label>
          <.input
            field={@capability_form[:category]}
            type="select"
            options={[
              {"Core", "core"},
              {"Supporting", "supporting"},
              {"Management", "management"},
              {"Strategic", "strategic"}
            ]}
            class="w-full text-sm"
          />
        </div>

        <div>
          <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1">
            Description
          </label>
          <.input
            field={@capability_form[:description]}
            type="textarea"
            rows={2}
            placeholder="What this capability enables..."
            class="w-full text-sm"
          />
        </div>

        <div class="flex items-center justify-end gap-3 pt-4 border-t border-neutral-100 dark:border-neutral-800">
          <button
            type="button"
            phx-click="close_capability_modal"
            class="px-4 py-2 text-xs text-neutral-600 hover:text-neutral-900"
          >
            Cancel
          </button>
          <button
            type="submit"
            class="px-4 py-2 text-xs bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900 font-medium"
          >
            {if @editing_capability, do: "Save Changes", else: "Create"}
          </button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end
end
