defmodule RavnerWeb.Components.DeliveryModals do
  @moduledoc """
    Overlays for the ownership delivery view, built on `<.synergy_modal>`.
  """
  use RavnerWeb, :html

  @doc """
    Invite a Project Manager or PM Supervisor to the delivery organization; shows the generated link once created.
  """
  attr :inviting_delivery?, :boolean, required: true
  attr :can_manage_delivery?, :boolean, required: true
  attr :delivery_invite_form, :any, required: true
  attr :generated_invite_link, :string, default: nil

  def invite_delivery_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@inviting_delivery?}
      id="invite-delivery-modal"
      show={true}
      title="Invite to Delivery Team"
      subtitle="Invite a new Project Manager or PM Supervisor to the internal delivery organization."
      on_close="close_invite_delivery"
      size={:md}
    >
      <%= if @generated_invite_link do %>
        <div class="mb-4 p-4 border border-blue-200 bg-blue-50/50 dark:border-blue-800 dark:bg-blue-950/30">
          <p class="text-xs font-medium text-blue-900 dark:text-blue-200 mb-2">
            Invitation link created successfully!
          </p>
          <input
            type="text"
            id="generated-delivery-invite-url"
            value={@generated_invite_link}
            readonly
            class="w-full text-xs font-mono px-3 py-2 border border-blue-300 dark:border-blue-700 bg-white dark:bg-neutral-900 rounded select-all"
          />
        </div>
        <div class="flex justify-end pt-2">
          <button
            type="button"
            phx-click="close_invite_delivery"
            class="btn-line text-xs py-2 px-4"
          >
            Done
          </button>
        </div>
      <% else %>
        <.form
          for={@delivery_invite_form}
          id="delivery-invite-form"
          phx-submit="send_delivery_invite"
          class="space-y-4"
        >
          <.input
            field={@delivery_invite_form[:email]}
            type="email"
            label="Email Address"
            required
            placeholder="pm@company.com"
          />
          <.input
            field={@delivery_invite_form[:name]}
            type="text"
            label="Full Name (Optional)"
            placeholder="Alex PM"
          />
          <%= if @can_manage_delivery? do %>
            <.input
              field={@delivery_invite_form[:role]}
              type="select"
              label="Role"
              options={[
                {"Project Manager", "project_manager"},
                {"PM Supervisor", "pm_supervisor"}
              ]}
            />
          <% else %>
            <input type="hidden" name="invite[role]" value="project_manager" />
          <% end %>
          <div class="flex justify-end gap-3 pt-4 border-t border-neutral-100 dark:border-neutral-700">
            <button
              type="button"
              phx-click="close_invite_delivery"
              class="btn-line text-xs py-2 px-4"
            >
              Cancel
            </button>
            <button
              type="submit"
              class="btn-line-filled text-xs py-2 px-4 bg-blue-600 hover:bg-blue-700 text-white"
            >
              Send Invitation
            </button>
          </div>
        </.form>
      <% end %>
    </.synergy_modal>
    """
  end

  @doc """
    Shows a generated one-time login link.
  """
  attr :one_time_login_link, :string, default: nil
  attr :one_time_login_user, :map, default: %{}

  def one_time_login_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@one_time_login_link}
      id="one-time-login-modal"
      show={true}
      title="One-Time Login Link Generated"
      subtitle="Valid for 48 hours. Allows single login to update password."
      on_close="close_one_time_login"
      size={:md}
    >
      <div class="mb-4">
        <label class="block text-xs uppercase tracking-wider text-neutral-500 mb-1.5 font-mono">
          Login URL for {@one_time_login_user.email}
        </label>
        <input
          type="text"
          id="one-time-login-url-input"
          value={@one_time_login_link}
          readonly
          class="w-full text-xs font-mono px-3 py-2 border border-neutral-200 dark:border-neutral-700 bg-neutral-50 dark:bg-neutral-900 rounded select-all"
        />
      </div>
      <:footer>
        <button
          type="button"
          phx-click="close_one_time_login"
          class="btn-line text-xs py-2 px-4"
        >
          Done
        </button>
      </:footer>
    </.synergy_modal>
    """
  end
end
