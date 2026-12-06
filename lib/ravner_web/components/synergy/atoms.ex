defmodule RavnerWeb.Components.Synergy.Atoms do
  @moduledoc """
  Synergy Design System — **Atoms**.

  Indivisible UI primitives preserving Ravner's minimalist editorial / hairline
  aesthetic with consistent semantic tones and light/dark parity.
  See `documentation/architecture/design-system.md` and `/admin/design-system`.
  """

  use Phoenix.Component

  import RavnerWeb.CoreComponents, only: [icon: 1]

  @tones [:neutral, :info, :success, :warning, :danger, :accent]

  @doc """
  Renders a compact rectangular hairline badge using canonical semantic tones.
  """
  attr :tone, :atom, default: :neutral, values: @tones
  attr :size, :atom, default: :xs, values: [:xs, :sm]
  attr :mono, :boolean, default: true
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def synergy_badge(assigns) do
    ~H"""
    <span
      class={[
        "inline-flex items-center gap-1 border uppercase tracking-wider font-medium rounded-sm",
        @mono && "font-mono",
        @size == :xs && "px-1.5 py-0.5 text-3xs",
        @size == :sm && "px-2 py-0.5 text-2xs",
        tone_classes(@tone),
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end

  @doc """
  Renders a rounded status pill with an optional leading status dot.
  """
  attr :tone, :atom, default: :neutral, values: @tones
  attr :dot, :boolean, default: false
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def synergy_pill(assigns) do
    ~H"""
    <span
      class={[
        "inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full border text-2xs font-medium",
        tone_classes(@tone),
        @class
      ]}
      {@rest}
    >
      <span :if={@dot} class={["w-1.5 h-1.5 rounded-full shrink-0", dot_classes(@tone)]} />
      {render_slot(@inner_block)}
    </span>
    """
  end

  @doc """
  Renders a Synergy action button (`:line`, `:filled`, `:ghost`, or `:danger`).
  """
  attr :type, :string, default: "button"
  attr :variant, :atom, default: :line, values: [:line, :filled, :ghost, :danger]
  attr :size, :atom, default: :sm, values: [:xs, :sm, :md]
  attr :icon, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(disabled form name value)
  slot :inner_block, required: true

  def synergy_button(assigns) do
    ~H"""
    <button
      type={@type}
      class={[
        "inline-flex items-center justify-center gap-1.5 uppercase tracking-wider transition-colors cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed",
        button_variant_classes(@variant),
        button_size_classes(@size),
        @class
      ]}
      {@rest}
    >
      <.icon :if={@icon} name={@icon} class="w-3.5 h-3.5 shrink-0" />
      {render_slot(@inner_block)}
    </button>
    """
  end

  @doc """
  Renders an uppercase tracking-wider eyebrow / section label.
  """
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def synergy_section_label(assigns) do
    ~H"""
    <span class={["section-label block", @class]} {@rest}>
      {render_slot(@inner_block)}
    </span>
    """
  end

  @doc """
  Renders a monospace keyboard shortcut or inline code chip.
  """
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def synergy_kbd(assigns) do
    ~H"""
    <kbd class={[
      "inline-flex items-center px-1.5 py-0.5 text-3xs font-mono border border-neutral-200 dark:border-neutral-700 bg-neutral-50 dark:bg-neutral-800 text-neutral-600 dark:text-neutral-300 rounded-sm",
      @class
    ]}>
      {render_slot(@inner_block)}
    </kbd>
    """
  end

  defp tone_classes(:neutral),
    do:
      "bg-neutral-100 text-neutral-700 border-neutral-200 dark:bg-neutral-800 dark:text-neutral-300 dark:border-neutral-700"

  defp tone_classes(:info),
    do:
      "bg-blue-50 text-blue-700 border-blue-200 dark:bg-blue-950/50 dark:text-blue-300 dark:border-blue-800"

  defp tone_classes(:success),
    do:
      "bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950/50 dark:text-emerald-300 dark:border-emerald-800"

  defp tone_classes(:warning),
    do:
      "bg-amber-50 text-amber-700 border-amber-200 dark:bg-amber-950/50 dark:text-amber-300 dark:border-amber-800"

  defp tone_classes(:danger),
    do:
      "bg-red-50 text-red-700 border-red-200 dark:bg-red-950/50 dark:text-red-300 dark:border-red-800"

  defp tone_classes(:accent),
    do:
      "bg-purple-50 text-purple-700 border-purple-200 dark:bg-purple-950/50 dark:text-purple-300 dark:border-purple-800"

  defp dot_classes(:neutral), do: "bg-neutral-400"
  defp dot_classes(:info), do: "bg-blue-500"
  defp dot_classes(:success), do: "bg-emerald-500"
  defp dot_classes(:warning), do: "bg-amber-500"
  defp dot_classes(:danger), do: "bg-red-500"
  defp dot_classes(:accent), do: "bg-purple-500"

  defp button_variant_classes(:line), do: "btn-line"
  defp button_variant_classes(:filled), do: "btn-line-filled"

  defp button_variant_classes(:ghost),
    do:
      "border border-transparent text-neutral-600 hover:text-neutral-900 hover:bg-neutral-100 dark:text-neutral-400 dark:hover:text-neutral-100 dark:hover:bg-neutral-800"

  defp button_variant_classes(:danger),
    do:
      "border border-red-300 text-red-700 hover:bg-red-600 hover:text-white hover:border-red-600 dark:border-red-800 dark:text-red-400 dark:hover:bg-red-700 dark:hover:text-white"

  defp button_size_classes(:xs), do: "!px-2.5 !py-1 !text-3xs"
  defp button_size_classes(:sm), do: "!px-3.5 !py-1.5 !text-xs"
  defp button_size_classes(:md), do: "!px-5 !py-2.5 !text-sm"
end
