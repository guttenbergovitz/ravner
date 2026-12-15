defmodule RavnerWeb.Components.Synergy.Organisms do
  @moduledoc """
  Synergy Design System — **Organisms**.

  High-level structural UI containers: page headers, hairline section cards,
  accessible modals, and stream-ready data tables.
  """

  use Phoenix.Component

  import RavnerWeb.CoreComponents, only: [icon: 1]

  alias Phoenix.LiveView.JS

  @doc """
  Renders a standardized page header with optional eyebrow, title, subtitle,
  `:badge`, `:back`, and `:actions` slots.
  """
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :eyebrow, :string, default: nil
  attr :class, :any, default: nil
  slot :badge
  slot :back
  slot :actions

  def synergy_page_header(assigns) do
    ~H"""
    <div class={[
      "flex flex-col sm:flex-row sm:items-end justify-between gap-4 mb-8 pb-4 border-b border-neutral-200 dark:border-neutral-800",
      @class
    ]}>
      <div>
        <div :if={@back != []} class="mb-2">
          {render_slot(@back)}
        </div>
        <p :if={@eyebrow} class="section-label mb-1">{@eyebrow}</p>
        <div class="flex items-center gap-3 flex-wrap">
          <h1 class="text-2xl font-normal tracking-tight text-neutral-900 dark:text-neutral-100">
            {@title}
          </h1>
          {render_slot(@badge)}
        </div>
        <p :if={@subtitle} class="text-sm font-normal text-neutral-500 dark:text-neutral-400 mt-1">
          {@subtitle}
        </p>
      </div>
      <div :if={@actions != []} class="flex items-center gap-2 shrink-0">
        {render_slot(@actions)}
      </div>
    </div>
    """
  end

  @doc """
  Renders a hairline `.card-line` section container with structured header,
  optional subtitle, and `:actions` slot.
  """
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :compact, :boolean, default: false
  attr :class, :any, default: nil
  attr :rest, :global
  slot :actions
  slot :inner_block, required: true

  def synergy_section_card(assigns) do
    ~H"""
    <section
      class={[
        "border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-900 transition-colors",
        @compact && "p-4",
        !@compact && "p-6",
        @class
      ]}
      {@rest}
    >
      <div class="flex items-start justify-between gap-4 mb-4 pb-3 border-b border-neutral-100 dark:border-neutral-800">
        <div>
          <h2 class="text-xs font-medium uppercase tracking-wider text-neutral-900 dark:text-neutral-100">
            {@title}
          </h2>
          <p :if={@subtitle} class="text-2xs text-neutral-400 dark:text-neutral-500 mt-0.5">
            {@subtitle}
          </p>
        </div>
        <div :if={@actions != []} class="flex items-center gap-2 shrink-0">
          {render_slot(@actions)}
        </div>
      </div>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc """
  Renders an accessible hairline modal overlay, replacing hand-rolled `fixed inset-0` divs.
  """
  attr :id, :string, required: true
  attr :dialog_id, :string, default: nil
  attr :show, :boolean, default: false
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :on_close, :string, required: true

  attr :target, :any,
    default: nil,
    doc: """
    Optional `phx-target` for the close bindings (close button, click away, Escape).
    Pass `@myself` when the modal is rendered inside a LiveComponent that owns the `on_close` event.
    """

  attr :size, :atom, default: :md, values: [:sm, :md, :lg, :xl]
  slot :inner_block, required: true
  slot :footer

  def synergy_modal(assigns) do
    assigns =
      assign(assigns, :close_cmd, modal_close_js(assigns.id, assigns.on_close, assigns.target))

    ~H"""
    <div
      :if={@show}
      id={@id}
      role="dialog"
      aria-modal="true"
      aria-labelledby={"#{@id}-title"}
      phx-window-keydown={@close_cmd}
      phx-key="Escape"
      class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 backdrop-blur-xs p-4"
    >
      <div
        id={@dialog_id}
        phx-click-away={@close_cmd}
        class={[
          "w-full bg-white dark:bg-neutral-900 border border-neutral-200 dark:border-neutral-700 shadow-xl overflow-hidden",
          modal_size_classes(@size)
        ]}
      >
        <div class="px-6 py-4 border-b border-neutral-100 dark:border-neutral-800 flex items-start justify-between gap-4">
          <div>
            <h3
              id={"#{@id}-title"}
              class="text-sm font-medium uppercase tracking-wider text-neutral-900 dark:text-neutral-100"
            >
              {@title}
            </h3>
            <p :if={@subtitle} class="text-2xs text-neutral-400 dark:text-neutral-500 mt-0.5">
              {@subtitle}
            </p>
          </div>
          <button
            type="button"
            phx-click={@close_cmd}
            aria-label="Close modal"
            class="text-neutral-400 hover:text-neutral-700 dark:hover:text-neutral-200 transition-colors cursor-pointer"
          >
            <.icon name="hero-x-mark" class="w-4 h-4" />
          </button>
        </div>

        <div class="p-6 max-h-[75vh] overflow-y-auto">
          {render_slot(@inner_block)}
        </div>

        <div
          :if={@footer != []}
          id={"#{@id}-footer"}
          class="px-6 py-3.5 border-t border-neutral-100 dark:border-neutral-800 bg-neutral-50/70 dark:bg-neutral-800/40 flex items-center justify-end gap-2"
        >
          {render_slot(@footer)}
        </div>
      </div>
    </div>
    """
  end

  @doc """
  Renders a hairline `.table-line` data table wrapper supporting both regular
  lists and LiveView `stream/3` collections (`rows={@streams.items}`).
  """
  attr :id, :string, required: true
  attr :rows, :any, required: true
  attr :row_id, :any, default: nil
  attr :class, :any, default: nil

  slot :col, required: true do
    attr :label, :string
    attr :class, :string
  end

  slot :empty

  def synergy_data_table(assigns) do
    assigns =
      with %{rows: %Phoenix.LiveView.LiveStream{}} <- assigns do
        assign(assigns, row_id: assigns.row_id || fn {id, _item} -> id end)
      end

    ~H"""
    <div class={[
      "border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-900 overflow-hidden",
      @class
    ]}>
      <div class="overflow-x-auto">
        <table class="table-line">
          <thead>
            <tr>
              <th :for={col <- @col} class={col[:class]}>{col[:label]}</th>
            </tr>
          </thead>
          <tbody id={@id} phx-update={is_struct(@rows, Phoenix.LiveView.LiveStream) && "stream"}>
            <tr
              :for={row <- @rows}
              id={@row_id && @row_id.(row)}
              class="transition-colors"
            >
              <td :for={col <- @col} class={col[:class]}>
                {render_slot(col, row)}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
    """
  end

  defp modal_close_js(id, on_close, nil) do
    JS.hide(
      to: "##{id}",
      transition: {"transition-opacity ease-in duration-100", "opacity-100", "opacity-0"}
    )
    |> JS.push(on_close)
  end

  defp modal_close_js(id, on_close, target) do
    JS.hide(
      to: "##{id}",
      transition: {"transition-opacity ease-in duration-100", "opacity-100", "opacity-0"}
    )
    |> JS.push(on_close, target: target)
  end

  defp modal_size_classes(:sm), do: "max-w-sm"
  defp modal_size_classes(:md), do: "max-w-lg"
  defp modal_size_classes(:lg), do: "max-w-2xl"
  defp modal_size_classes(:xl), do: "max-w-4xl"
end
