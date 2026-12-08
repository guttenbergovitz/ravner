defmodule RavnerWeb.Components.OwnershipNav do
  @moduledoc """
  Shared top-level tab navigation for Ownership & Architecture views
  (`/ownership`, `/ownership/delivery`, `/ownership/landscape`), keeping
  role-based tabs and Asset Triage links consistent across all pages (ADR 0024).
  """
  use RavnerWeb, :html

  attr :active, :atom, required: true, values: [:brands, :delivery, :landscape]
  attr :current_scope, :any, default: nil
  attr :class, :string, default: "mb-8"

  def ownership_tabs(assigns) do
    ~H"""
    <div
      id="ownership-shared-tabs"
      class={[
        "flex items-center gap-6 border-b border-neutral-100 pb-px dark:border-neutral-800 overflow-x-auto whitespace-nowrap",
        @class
      ]}
    >
      <.link
        navigate={~p"/ownership"}
        class={[
          "text-xs font-normal uppercase tracking-widest pb-4 border-b-2 transition-all duration-200",
          tab_class(@active == :brands)
        ]}
      >
        Brands &amp; Organizations
      </.link>
      <%= if is_nil(@current_scope) or @current_scope.role in [:admin, :editor, :delivery_head, :pm_supervisor, :project_manager] do %>
        <.link
          navigate={~p"/ownership/delivery"}
          class={[
            "text-xs font-normal uppercase tracking-widest pb-4 border-b-2 transition-all duration-200",
            tab_class(@active == :delivery)
          ]}
        >
          Delivery &amp; PM Hierarchy
        </.link>
      <% end %>
      <.link
        navigate={~p"/ownership/landscape"}
        class={[
          "text-xs font-normal uppercase tracking-widest pb-4 border-b-2 transition-all duration-200 flex items-center gap-1.5",
          tab_class(@active == :landscape)
        ]}
      >
        <.icon name="hero-squares-plus" class="w-3.5 h-3.5" /> Digital Landscape
      </.link>
      <%= if is_nil(@current_scope) or @current_scope.role in [:admin, :editor] do %>
        <.link
          navigate={~p"/admin/triage"}
          class="text-xs font-normal uppercase tracking-widest pb-4 border-b-2 border-transparent text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-300 transition-all duration-200 flex items-center gap-1.5"
        >
          <.icon name="hero-funnel" class="w-3.5 h-3.5" /> Asset Triage
        </.link>
      <% end %>
    </div>
    """
  end

  defp tab_class(true),
    do:
      "border-neutral-900 text-neutral-900 font-medium dark:border-neutral-100 dark:text-neutral-100"

  defp tab_class(false),
    do: "border-transparent text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-300"
end
