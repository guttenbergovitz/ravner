defmodule RavnerWeb.Components.InviteModals do
  @moduledoc """
    Overlays for the admin invites view, built on `<.synergy_modal>`.
  """
  use RavnerWeb, :html

  @doc """
    Invite composition form shown on the `:new` live action.
  """
  attr :live_action, :atom, required: true
  attr :form, :any, required: true
  attr :role_options, :list, default: []
  attr :project_options, :list, default: []
  attr :brand_options, :list, default: []
  attr :org_options, :list, default: []
  attr :supervisor_options, :list, default: []

  def invite_form_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@live_action == :new}
      id="invite-form-modal"
      show={true}
      title="Send invite"
      on_close="cancel"
      size={:md}
    >
      <.form
        for={@form}
        id="invite-form"
        phx-change="validate"
        phx-submit="send_invite"
        class="space-y-6"
      >
        <.input
          field={@form[:email]}
          type="email"
          label="Email"
          placeholder="colleague@example.com"
          required
        />
        <.input field={@form[:name]} type="text" label="Name (optional)" placeholder="Full name" />
        <.input
          field={@form[:role]}
          type="select"
          label="Role"
          options={@role_options}
        />

        <%= if to_string(@form[:role].value) in ["project_manager", "product_owner"] do %>
          <.input
            field={@form[:target_project_id]}
            type="select"
            label="Assigned Project"
            options={@project_options}
          />
          <p class="text-2xs text-neutral-500 -mt-4">
            Upon activation, the user will be automatically assigned as the {if to_string(
                                                                                  @form[:role].value
                                                                                ) ==
                                                                                  "project_manager",
                                                                                do: "Project Manager",
                                                                                else: "Product Owner"} for this project.
          </p>
        <% end %>

        <%= if to_string(@form[:role].value) == "brand_manager" do %>
          <.input
            field={@form[:target_brand_id]}
            type="select"
            label="Assigned Brand"
            options={@brand_options}
          />
          <p class="text-2xs text-neutral-500 -mt-4">
            Upon activation, the user will be assigned as the Brand Manager.
          </p>
        <% end %>

        <%= if to_string(@form[:role].value) == "organization_manager" do %>
          <.input
            field={@form[:target_organization_id]}
            type="select"
            label="Assigned Company / Organization"
            options={@org_options}
          />
          <p class="text-2xs text-neutral-500 -mt-4">
            Upon activation, the user will be assigned as the Company Manager.
          </p>
        <% end %>

        <%= if to_string(@form[:role].value) in ["project_manager", "pm_supervisor"] do %>
          <.input
            field={@form[:supervisor_id]}
            type="select"
            label="Supervisor (Optional)"
            options={@supervisor_options}
          />
        <% end %>

        <div class="flex items-center gap-3 pt-4">
          <button type="submit" class="btn-line-filled flex-1 justify-center text-xs">
            Send invite
          </button>
          <button type="button" phx-click="cancel" class="btn-line flex-1 justify-center text-xs">
            Cancel
          </button>
        </div>
      </.form>
    </.synergy_modal>
    """
  end

  @doc """
    Shows the generated or selected invite link.
  """
  attr :selected_invite_link, :string, default: nil

  def invite_link_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@selected_invite_link}
      id="invite-link-modal"
      show={true}
      title="Invite Link Generated"
      on_close="close_invite_link"
      size={:md}
    >
      <p class="text-xs text-neutral-500 dark:text-neutral-400 mb-4">
        Share this invitation link with the user. It is valid for 48 hours and allows them to activate their account and set a password.
      </p>

      <div class="mb-4">
        <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1.5 font-mono">
          Invitation URL
        </label>
        <input
          type="text"
          id="invite-url-input"
          value={@selected_invite_link}
          readonly
          class="w-full text-xs font-mono px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-neutral-50 dark:bg-neutral-900 rounded select-all"
        />
      </div>
      <:footer>
        <button
          type="button"
          phx-click="close_invite_link"
          class="btn-line text-xs"
        >
          Done
        </button>
      </:footer>
    </.synergy_modal>
    """
  end
end
