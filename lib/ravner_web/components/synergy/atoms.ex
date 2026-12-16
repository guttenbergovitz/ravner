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
        "inline-flex items-center gap-1 border font-medium rounded-sm",
        @mono && "font-mono",
        @size == :xs && "px-1.5 py-0.5 text-xs",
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
        "inline-flex items-center justify-center gap-1.5 transition-colors cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed",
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
      "inline-flex items-center px-1.5 py-0.5 text-xs font-mono border border-(--border) bg-(--surface-muted) text-(--muted) rounded-sm",
      @class
    ]}>
      {render_slot(@inner_block)}
    </kbd>
    """
  end

  defp tone_classes(:neutral),
    do: "bg-(--surface-muted) text-(--muted) border-(--border)"

  defp tone_classes(:info),
    do: "bg-(--info-soft) text-(--info) border-(--info)"

  defp tone_classes(:success),
    do: "bg-(--success-soft) text-(--success) border-(--success)"

  defp tone_classes(:warning),
    do: "bg-(--warning-soft) text-(--warning) border-(--warning)"

  defp tone_classes(:danger),
    do: "bg-(--danger-soft) text-(--danger) border-(--danger)"

  defp tone_classes(:accent),
    do: "bg-(--info-soft) text-(--info) border-(--info)"

  defp dot_classes(:neutral), do: "bg-(--muted)"
  defp dot_classes(:info), do: "bg-(--info)"
  defp dot_classes(:success), do: "bg-(--success)"
  defp dot_classes(:warning), do: "bg-(--warning)"
  defp dot_classes(:danger), do: "bg-(--danger)"
  defp dot_classes(:accent), do: "bg-(--accent-action)"

  defp button_variant_classes(:line), do: "btn-line"
  defp button_variant_classes(:filled), do: "btn-line-filled"

  defp button_variant_classes(:ghost),
    do:
      "border border-transparent text-(--muted) hover:text-(--text-strong) hover:bg-(--surface-muted)"

  defp button_variant_classes(:danger),
    do:
      "border border-(--danger) text-(--danger) hover:bg-(--danger) hover:text-(--on-accent) hover:border-(--danger)"

  defp button_size_classes(:xs), do: "!px-2.5 !py-1 !text-3xs"
  defp button_size_classes(:sm), do: "!px-3.5 !py-1.5 !text-xs"
  defp button_size_classes(:md), do: "!px-5 !py-2.5 !text-sm"
end
