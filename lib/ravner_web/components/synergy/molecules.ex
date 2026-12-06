defmodule RavnerWeb.Components.Synergy.Molecules do
  @moduledoc """
  Synergy Design System — **Molecules**.

  Focused compositions of Synergy atoms: KPI stat cards, empty states,
  segmented tab bars, and key/value metadata rows.
  """

  use Phoenix.Component

  import RavnerWeb.CoreComponents, only: [icon: 1]

  @tones [:neutral, :info, :success, :warning, :danger, :accent]

  @doc """
  Renders a hairline KPI stat card with uppercase label, light display value,
  optional semantic accent tone, and optional helper hint.
  """
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :hint, :string, default: nil
  attr :tone, :atom, default: :neutral, values: @tones
  attr :class, :any, default: nil
  attr :rest, :global

  def synergy_stat_card(assigns) do
    ~H"""
    <div
      class={[
        "border border-neutral-200 dark:border-neutral-700 bg-white dark:bg-neutral-900 p-4 transition-colors",
        @class
      ]}
      {@rest}
    >
      <p class="section-label mb-1.5">{@label}</p>
      <p class={["text-2xl font-light tracking-tight", value_tone_classes(@tone)]}>
        {@value}
      </p>
      <p :if={@hint} class="text-2xs text-neutral-400 dark:text-neutral-500 mt-1">
        {@hint}
      </p>
    </div>
    """
  end

  @doc """
  Renders a standardized empty-state container with icon, title, description,
  and optional `:actions` slot.
  """
  attr :icon, :string, default: "hero-inbox"
  attr :title, :string, required: true
  attr :description, :string, default: nil
  attr :class, :any, default: nil
  slot :actions

  def synergy_empty_state(assigns) do
    ~H"""
    <div class={[
      "border border-dashed border-neutral-200 dark:border-neutral-700 px-6 py-10 text-center",
      @class
    ]}>
      <.icon name={@icon} class="w-7 h-7 mx-auto mb-2.5 text-neutral-300 dark:text-neutral-600" />
      <p class="text-sm font-light text-neutral-700 dark:text-neutral-200">{@title}</p>
      <p
        :if={@description}
        class="text-xs text-neutral-400 dark:text-neutral-500 mt-1 max-w-md mx-auto"
      >
        {@description}
      </p>
      <div :if={@actions != []} class="mt-4 flex items-center justify-center gap-2">
        {render_slot(@actions)}
      </div>
    </div>
    """
  end

  @doc """
  Renders a segmented tab bar backed by a LiveView click event.

  `tabs` is a list of `{id, label}` or `{id, label, count}` tuples.
  """
  attr :tabs, :list, required: true
  attr :active, :any, required: true
  attr :event, :string, default: "set_tab"
  attr :param, :string, default: "tab"
  attr :class, :any, default: nil

  def synergy_tab_bar(assigns) do
    ~H"""
    <div class={[
      "inline-flex bg-neutral-100 dark:bg-neutral-800 p-1 rounded-md border border-neutral-200/80 dark:border-neutral-700/80",
      @class
    ]}>
      <%= for tab <- @tabs do %>
        <% {tab_id, label, count} = normalize_tab(tab) %>
        <% active? = @active == tab_id %>
        <button
          type="button"
          phx-click={@event}
          phx-value-tab={if @param == "tab", do: tab_id, else: nil}
          class={[
            "px-3.5 py-1.5 text-xs font-medium rounded-sm transition-colors cursor-pointer inline-flex items-center gap-1.5",
            active? &&
              "bg-white text-neutral-900 shadow-xs dark:bg-neutral-700 dark:text-neutral-100",
            !active? &&
              "text-neutral-500 hover:text-neutral-800 dark:text-neutral-400 dark:hover:text-neutral-200"
          ]}
        >
          <span>{label}</span>
          <span
            :if={!is_nil(count)}
            class={[
              "text-3xs font-mono px-1.5 py-0.25 rounded-sm",
              active? && "bg-neutral-100 text-neutral-700 dark:bg-neutral-800 dark:text-neutral-200",
              !active? &&
                "bg-neutral-200/70 text-neutral-500 dark:bg-neutral-700/70 dark:text-neutral-400"
            ]}
          >
            {count}
          </span>
        </button>
      <% end %>
    </div>
    """
  end

  @doc """
  Renders a clean key/value metadata row for detail panels.
  """
  attr :label, :string, required: true
  attr :value, :any, default: nil
  attr :mono, :boolean, default: false
  attr :class, :any, default: nil
  slot :inner_block

  def synergy_key_value(assigns) do
    ~H"""
    <div class={[
      "flex items-baseline justify-between gap-4 py-2 border-b border-neutral-100 dark:border-neutral-800 last:border-b-0",
      @class
    ]}>
      <span class="section-label shrink-0">{@label}</span>
      <span class={[
        "text-xs text-neutral-900 dark:text-neutral-100 text-right truncate",
        @mono && "font-mono"
      ]}>
        <%= if @inner_block != [] do %>
          {render_slot(@inner_block)}
        <% else %>
          {@value || "—"}
        <% end %>
      </span>
    </div>
    """
  end

  defp normalize_tab({id, label}), do: {id, label, nil}
  defp normalize_tab({id, label, count}), do: {id, label, count}

  defp value_tone_classes(:neutral), do: "text-neutral-900 dark:text-neutral-100"
  defp value_tone_classes(:info), do: "text-blue-600 dark:text-blue-400"
  defp value_tone_classes(:success), do: "text-emerald-600 dark:text-emerald-400"
  defp value_tone_classes(:warning), do: "text-amber-600 dark:text-amber-400"
  defp value_tone_classes(:danger), do: "text-red-600 dark:text-red-400"
  defp value_tone_classes(:accent), do: "text-purple-600 dark:text-purple-400"
end
