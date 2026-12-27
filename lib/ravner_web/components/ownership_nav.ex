defmodule RavnerWeb.Components.OwnershipNav do
  @moduledoc """
  Shared top-level tab navigation for Ownership & Architecture views
  (`/ownership`, `/ownership/discovery`, `/ownership/delivery`, `/ownership/landscape`), keeping
  role-based tabs and Asset Triage links consistent across all pages (ADR 0024).
  """
  use RavnerWeb, :html

  attr :active, :atom, required: true, values: [:brands, :discovery, :delivery, :landscape]
  attr :current_scope, :any, default: nil
  attr :class, :string, default: "mb-8"

  def ownership_tabs(assigns) do
    ~H"""
    <div
      id="ownership-shared-tabs"
      class={[
        "flex items-center gap-6 border-b border-(--border) overflow-x-auto whitespace-nowrap",
        @class
      ]}
    >
      <.link
        navigate={~p"/ownership"}
        class={["tab-line no-underline"]}
        aria-selected={to_string(@active == :brands)}
      >
        Brands &amp; Organizations
      </.link>
      <.link
        navigate={~p"/ownership/discovery"}
        class={["tab-line no-underline"]}
        aria-selected={to_string(@active == :discovery)}
      >
        Discovery
      </.link>
      <%= if is_nil(@current_scope) or @current_scope.role in [:admin, :editor, :delivery_head, :pm_supervisor, :project_manager] do %>
        <.link
          navigate={~p"/ownership/delivery"}
          class={["tab-line no-underline"]}
          aria-selected={to_string(@active == :delivery)}
        >
          Delivery &amp; PM Hierarchy
        </.link>
      <% end %>
      <.link
        navigate={~p"/ownership/landscape"}
        class={["tab-line no-underline"]}
        aria-selected={to_string(@active == :landscape)}
      >
        Digital Landscape
      </.link>
      <%= if is_nil(@current_scope) or @current_scope.role in [:admin, :editor] do %>
        <.link
          navigate={~p"/admin/triage"}
          class="tab-line no-underline"
          aria-selected="false"
        >
          Asset Triage
        </.link>
      <% end %>
    </div>
    """
  end
end
