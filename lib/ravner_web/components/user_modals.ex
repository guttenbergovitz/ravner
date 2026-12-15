defmodule RavnerWeb.Components.UserModals do
  @moduledoc """
    Overlays for the admin users view, built on `<.synergy_modal>`.
  """
  use RavnerWeb, :html

  @doc """
    User create/edit form shown on the `:new` and `:edit` live actions.
  """
  attr :live_action, :atom, required: true
  attr :form, :any, required: true
  attr :user, :map, default: %{}
  attr :supervisors, :list, default: []
  attr :manual_password_form, :any, default: nil

  def user_form_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@live_action in [:new, :edit]}
      id="user-form-modal"
      show={true}
      title={if @live_action == :new, do: "New user", else: "Edit user"}
      on_close="cancel"
      size={:md}
    >
      <.form for={@form} id="user-form" phx-change="validate" phx-submit="save" class="space-y-6">
        <%= if @live_action == :new do %>
          <.input field={@form[:email]} type="email" label="Email" placeholder="user@example.com" />
          <.input field={@form[:name]} type="text" label="Name" placeholder="Full name" />
          <.input
            field={@form[:password]}
            type="password"
            label="Password"
            placeholder="Min. 12 characters"
          />
          <.input
            field={@form[:password_confirmation]}
            type="password"
            label="Confirm password"
            placeholder="Repeat password"
          />
        <% else %>
          <div class="text-sm font-normal text-neutral-500 border-b border-neutral-200 pb-4">
            {@user.email}
          </div>
          <.input field={@form[:name]} type="text" label="Name" />
        <% end %>

        <.input
          field={@form[:role]}
          type="select"
          label="Role"
          options={[
            {"Viewer", "viewer"},
            {"Editor", "editor"},
            {"Admin", "admin"},
            {"Brand Manager", "brand_manager"},
            {"Company Manager", "organization_manager"},
            {"Product Owner", "product_owner"},
            {"Delivery Head", "delivery_head"},
            {"PM Supervisor", "pm_supervisor"},
            {"Project Manager", "project_manager"}
          ]}
        />

        <.input
          field={@form[:supervisor_id]}
          type="select"
          label="Supervisor (Optional)"
          prompt="No Supervisor"
          options={Enum.map(@supervisors, fn s -> {s.name || s.email, s.id} end)}
        />

        <%= if @live_action == :edit do %>
          <.input field={@form[:active]} type="checkbox" label="Active" />
        <% end %>

        <div class="flex items-center gap-3 pt-4">
          <button type="submit" class="btn-line-filled flex-1 justify-center text-xs">
            {if @live_action == :new, do: "Create user", else: "Save changes"}
          </button>
          <button type="button" phx-click="cancel" class="btn-line flex-1 justify-center text-xs">
            Cancel
          </button>
        </div>
      </.form>

      <%= if @live_action == :edit do %>
        <div class="border-t border-neutral-200 pt-6 mt-6 space-y-4">
          <h3 class="text-sm font-normal tracking-wide uppercase text-neutral-500">
            Password & Access Management
          </h3>

          <button
            type="button"
            phx-click="generate_one_time_login"
            phx-value-id={@user.id}
            id="generate-one-time-login-btn"
            class="w-full px-4 py-2 border border-neutral-200 text-xs font-normal tracking-wide uppercase transition-all hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700 text-amber-700 dark:text-amber-400"
          >
            Generate One-Time Login Link (48h)
          </button>

          <button
            type="button"
            phx-click="reset_password_token"
            phx-value-id={@user.id}
            data-confirm={"Send password reset link to #{@user.email}?"}
            class="w-full px-4 py-2 border border-neutral-200 text-xs font-normal tracking-wide uppercase transition-all hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700"
          >
            Send reset link via email
          </button>

          <button
            type="button"
            phx-click="reset_password_random"
            phx-value-id={@user.id}
            data-confirm={"Generate and send a random password to #{@user.email}?"}
            class="w-full px-4 py-2 border border-neutral-200 text-xs font-normal tracking-wide uppercase transition-all hover:bg-neutral-50 dark:border-neutral-700 dark:hover:bg-neutral-700"
          >
            Generate random password
          </button>

          <div class="border-t border-neutral-100 pt-4">
            <p class="text-xs font-normal text-neutral-500 mb-3">Set password manually</p>

            <.form
              for={@manual_password_form}
              id="manual-password-form"
              phx-submit="reset_password_manual"
              class="space-y-3"
            >
              <.input
                field={@manual_password_form[:password]}
                type="password"
                label="New password"
                placeholder="Min. 12 characters"
              />
              <.input
                field={@manual_password_form[:password_confirmation]}
                type="password"
                label="Confirm password"
              />
              <button type="submit" class="btn-line-filled w-full justify-center text-xs">
                Set password
              </button>
            </.form>
          </div>
        </div>

        <div class="border-t border-red-100 pt-6 mt-6">
          <button
            type="button"
            phx-click="delete_user"
            phx-value-id={@user.id}
            data-confirm={"Are you sure you want to delete #{@user.email}? This cannot be undone."}
            class="w-full px-4 py-2 border border-red-200 text-red-600 text-xs font-normal tracking-wide uppercase transition-all hover:bg-red-50 cursor-pointer"
          >
            Delete user
          </button>
        </div>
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
          class="btn-line text-xs"
        >
          Done
        </button>
      </:footer>
    </.synergy_modal>
    """
  end
end
