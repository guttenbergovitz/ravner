defmodule RavnerWeb.Components.Synergy.Molecules do
  @moduledoc """
  Synergy Design System — **Molecules**.

  Focused compositions of Synergy atoms: KPI stat cards, empty states,
  segmented tab bars, search/filter toolbars, and key/value metadata rows.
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
  Renders a search-and-filter toolbar: a debounced search input, optional labelled
  filter `<select>` controls, and an optional `:actions` slot.

  Every control lives in a single `<form>`, so changing any of them pushes one
  LiveView event (`event`) carrying all control values at once, e.g.
  `%{"query" => "billing", "provider" => "github"}`.

  `filters` is a list of maps:

      %{name: "provider", label: "Provider", value: @filter_provider,
        options: [{"all", "All Providers"}, {"github", "GitHub"}]}

  When `on_reset` is set, a Reset button is rendered while the bar is active:
  `query` is not blank, or a filter `value` differs from its first option — list
  the unfiltered option first. The button pushes `on_reset` with `query` set to
  `""` and sends no filter values, so the handler must treat missing filter keys
  as their defaults (the same event as `event` works when it already does).

  Two densities share this contract:

    * boxed (default) — bordered toolbar for index pages with several filters;
    * `compact` — borderless single row for detail pages with one search field,
      with the reset button labelled "Clear" by default.

  """
  attr :id, :string, required: true
  attr :query, :string, required: true
  attr :label, :string, default: "Search"
  attr :placeholder, :string, default: "Search..."
  attr :event, :string, default: "filter"
  # :any instead of :integer so callers may pass an explicit nil (disables debouncing)
  attr :debounce, :any, default: 200
  attr :filters, :list, default: []
  attr :on_reset, :string, default: nil
  attr :reset_label, :string, default: nil
  attr :compact, :boolean, default: false
  attr :autocomplete, :string, default: "off"
  attr :class, :any, default: nil
  slot :actions

  def synergy_filter_bar(assigns) do
    ~H"""
    <div
      id={@id}
      class={[
        if(@compact,
          do: "flex items-center gap-4",
          else:
            "flex flex-col md:flex-row md:items-center md:justify-between gap-4 bg-neutral-50/50 p-4 border border-neutral-200 dark:bg-neutral-800/40 dark:border-neutral-700"
        ),
        @class
      ]}
    >
      <form
        id={"#{@id}-form"}
        phx-change={@event}
        phx-submit={@event}
        class={
          if(@compact,
            do: "flex flex-wrap items-center gap-4 w-full sm:w-auto",
            else: "flex flex-col sm:flex-row sm:items-center gap-3 flex-1"
          )
        }
      >
        <div class={if(@compact, do: "relative w-full sm:w-96", else: "relative flex-1 max-w-md")}>
          <label for={"#{@id}-query"} class="sr-only">{@label}</label>
          <.icon
            name="hero-magnifying-glass"
            class="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-neutral-400"
          />
          <input
            type="text"
            name="query"
            id={"#{@id}-query"}
            value={@query}
            placeholder={@placeholder}
            autocomplete={@autocomplete}
            phx-debounce={@debounce}
            class={[
              "w-full border border-neutral-200 bg-white text-neutral-900 placeholder-neutral-400 focus:outline-none focus:border-neutral-900 transition-colors dark:border-neutral-700 dark:bg-neutral-800 dark:text-neutral-100 dark:placeholder-neutral-500 dark:focus:border-neutral-300",
              if(@compact,
                do: "pl-10 pr-4 py-2.5 text-sm font-light",
                else: "pl-9 pr-3 py-2 text-xs font-light"
              )
            ]}
          />
        </div>

        <div :if={@filters != []} class="flex flex-wrap items-center gap-x-4 gap-y-2">
          <div :for={filter <- @filters} class="flex items-center gap-1.5">
            <label for={"#{@id}-#{filter.name}"} class="section-label">
              {filter.label}
            </label>
            <select
              name={filter.name}
              id={"#{@id}-#{filter.name}"}
              class={[
                "border border-neutral-200 bg-white focus:outline-none focus:border-neutral-900 transition-colors dark:border-neutral-700 dark:bg-neutral-800 dark:focus:border-neutral-300",
                if(@compact,
                  do: "pl-3 pr-8 py-2.5 text-sm font-light text-neutral-900 dark:text-neutral-100",
                  else: "py-1.5 px-2 text-xs text-neutral-800 dark:text-neutral-200"
                )
              ]}
            >
              <option
                :for={{value, label} <- filter.options}
                value={value}
                selected={value == filter.value}
              >
                {label}
              </option>
            </select>
          </div>
        </div>

        <button
          :if={@on_reset && active?(@query, @filters)}
          id={"#{@id}-reset"}
          type="button"
          phx-click={@on_reset}
          phx-value-query=""
          class="text-xs font-normal text-neutral-500 hover:text-neutral-900 transition-colors cursor-pointer dark:text-neutral-400 dark:hover:text-neutral-100"
        >
          {reset_label(@reset_label, @compact)}
        </button>
      </form>

      <div :if={@actions != []} class="flex flex-wrap items-center gap-2 shrink-0">
        {render_slot(@actions)}
      </div>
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

  defp active?(query, filters) do
    String.trim(query) != "" or Enum.any?(filters, &filter_active?/1)
  end

  defp filter_active?(%{value: value, options: [{default, _} | _]}), do: value != default
  defp filter_active?(_filter), do: false

  defp reset_label(nil, true), do: "Clear"
  defp reset_label(nil, false), do: "Reset"
  defp reset_label(label, _compact), do: label

  defp value_tone_classes(:neutral), do: "text-neutral-900 dark:text-neutral-100"
  defp value_tone_classes(:info), do: "text-blue-600 dark:text-blue-400"
  defp value_tone_classes(:success), do: "text-emerald-600 dark:text-emerald-400"
  defp value_tone_classes(:warning), do: "text-amber-600 dark:text-amber-400"
  defp value_tone_classes(:danger), do: "text-red-600 dark:text-red-400"
  defp value_tone_classes(:accent), do: "text-purple-600 dark:text-purple-400"
end
