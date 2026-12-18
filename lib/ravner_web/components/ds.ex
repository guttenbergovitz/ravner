defmodule RavnerWeb.DS do
  @moduledoc """
  Ravner component library, built to the Seder design system
  (`documentation/design-system/components.md` in the Seder repository).

  Every component uses the semantic tokens and atom classes in `assets/css/app.css`
  (`.btn-line`, `.btn-line-filled`, `.input-line`, `.card-line`, `.form-label`,
  `.tab-list`, `.tab-line`, `.eyebrow`). No raw colours here.

  New shared UI belongs in this module. Page modules compose these components
  rather than defining their own button, tab or card styles.
  """
  use Phoenix.Component

  @mark_path Path.expand("../../../assets/design/ravner-mark.svg", __DIR__)
  @external_resource @mark_path
  @mark_inner @mark_path
              |> File.read!()
              |> then(&Regex.run(~r{<svg[^>]*>(.*)</svg>}s, &1, capture: :all_but_first))
              |> hd()
              |> String.replace(~r{<title[^>]*>.*?</title>}s, "")
              |> String.trim()

  @doc "Ravner rune mark. Colour comes from the surrounding text colour (currentColor)."
  attr :class, :any, default: nil

  def brand_mark(assigns) do
    assigns = assign(assigns, :inner, @mark_inner)

    ~H"""
    <svg
      viewBox="7 7 114 114"
      fill="currentColor"
      aria-hidden="true"
      class={["shrink-0", @class]}
    >
      {Phoenix.HTML.raw(@inner)}
    </svg>
    """
  end

  @doc "Rune mark with the Ravner name in DM Serif Text. The accent colour marks the symbol."
  attr :navigate, :string, default: "/"
  attr :class, :any, default: nil

  def wordmark(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      class={[
        "inline-flex items-center gap-2 font-display text-xl text-(--text-strong) no-underline",
        @class
      ]}
    >
      <.brand_mark class="size-7 text-(--accent)" /> Ravner
    </.link>
    """
  end

  @doc "Bordered surface for grouping one related block. Use sparingly; prefer spacing."
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def card(assigns) do
    ~H"""
    <div class={["card-line", @class]} {@rest}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "Small mono uppercase label above a heading, in the accent colour."
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def eyebrow(assigns) do
    ~H"""
    <p class={["eyebrow", @class]}>{render_slot(@inner_block)}</p>
    """
  end

  @doc "Label above a form field (DM Sans 600, 12px)."
  attr :for, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def field_label(assigns) do
    ~H"""
    <label for={@for} class={["form-label", @class]}>{render_slot(@inner_block)}</label>
    """
  end

  @doc "Horizontal tablist with an underline under the tabs. Wrap `tab/1` buttons."
  attr :label, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def tab_list(assigns) do
    ~H"""
    <div role="tablist" aria-label={@label} class={["tab-list", @class]}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc """
  A tab. Renders a button for `phx-click` handling, or a link when `patch` or `navigate` is set.
  """
  attr :active, :boolean, default: false
  attr :patch, :string, default: nil
  attr :navigate, :string, default: nil
  attr :class, :any, default: nil

  attr :rest, :global,
    include:
      ~w(id type disabled onclick phx-click phx-hook phx-value-tab phx-value-scope phx-target)

  slot :inner_block, required: true

  def tab(assigns) do
    ~H"""
    <%= cond do %>
      <% @patch -> %>
        <.link
          patch={@patch}
          role="tab"
          aria-selected={to_string(@active)}
          class={["tab-line", @class]}
          {@rest}
        >
          {render_slot(@inner_block)}
        </.link>
      <% @navigate -> %>
        <.link
          navigate={@navigate}
          role="tab"
          aria-selected={to_string(@active)}
          class={["tab-line", @class]}
          {@rest}
        >
          {render_slot(@inner_block)}
        </.link>
      <% true -> %>
        <button
          type="button"
          role="tab"
          aria-selected={to_string(@active)}
          class={["tab-line", @class]}
          {@rest}
        >
          {render_slot(@inner_block)}
        </button>
    <% end %>
    """
  end

  @doc "Breadcrumb trail. Items are `{label, path}`; the last item (path nil) is the current page."
  attr :items, :list, required: true
  attr :class, :any, default: nil

  def breadcrumb(assigns) do
    ~H"""
    <nav
      aria-label="Breadcrumb"
      class={["flex min-h-5 flex-wrap items-center gap-2 text-sm text-(--muted)", @class]}
    >
      <%= for {{label, path}, i} <- Enum.with_index(@items) do %>
        <span :if={i > 0} aria-hidden="true">/</span>
        <%= if path do %>
          <.link navigate={path} class="hover:text-(--text-strong) transition-colors">{label}</.link>
        <% else %>
          <span aria-current="page" class="text-(--text-strong)">{label}</span>
        <% end %>
      <% end %>
    </nav>
    """
  end

  @doc "KPI tile: serif value, mono label, muted note. Link when `navigate` is set."
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :note, :string, default: nil
  attr :navigate, :string, default: nil
  attr :meter, :integer, default: nil
  attr :size, :string, default: "lg", values: ["lg", "sm"]
  attr :class, :any, default: nil

  def metric(assigns) do
    ~H"""
    <.link
      :if={@navigate}
      navigate={@navigate}
      class={["card-line block transition-colors hover:border-(--border-strong)", @class]}
    >
      <.metric_body label={@label} value={@value} note={@note} meter={@meter} size={@size} />
    </.link>
    <div :if={!@navigate} class={["card-line min-w-0", @class]}>
      <.metric_body label={@label} value={@value} note={@note} meter={@meter} size={@size} />
    </div>
    """
  end

  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :note, :string, default: nil
  attr :meter, :integer, default: nil
  attr :size, :string, default: "lg"

  defp metric_body(assigns) do
    ~H"""
    <p class={[
      "font-display tabular-nums text-(--text-strong) break-words",
      @size == "sm" && "text-xl",
      @size != "sm" && "text-3xl"
    ]}>
      {@value}
    </p>
    <p class="text-sm font-medium text-(--text) break-words">{@label}</p>
    <p :if={@note} class="mt-1 text-xs text-(--muted) break-words">{@note}</p>
    <.meter :if={@meter} value={@meter} class="mt-3" />
    """
  end

  @doc "Progress bar, 0–100. Tone follows the value: >=80 success, >=50 warning, else danger."
  attr :value, :integer, required: true
  attr :class, :any, default: nil

  def meter(assigns) do
    assigns = assign(assigns, :tone, meter_tone(assigns.value))

    ~H"""
    <progress class={["meter", "meter-#{@tone}", @class]} value={@value} max="100" aria-label="Score">
    </progress>
    """
  end

  defp meter_tone(v) when v >= 80, do: "success"
  defp meter_tone(v) when v >= 50, do: "warning"
  defp meter_tone(_), do: "danger"

  @doc "Single-value bar, 0–100, fixed tone. Native progress element, no inline width."
  attr :value, :any, required: true
  attr :tone, :atom, default: :info, values: [:neutral, :info, :success, :warning, :danger]
  attr :label, :string, default: nil
  attr :class, :any, default: nil

  def bar(assigns) do
    ~H"""
    <progress
      class={["meter", "meter-#{@tone}", @class]}
      value={@value}
      max="100"
      aria-label={@label}
    >
    </progress>
    """
  end

  @doc """
  Donut chart from segments `%{value, tone, label}`. Pure SVG, values as attributes (no inline style).
  Tones: :success, :info, :warning, :danger, :muted, :border. Track ring shows when empty.
  """
  attr :segments, :list, required: true
  attr :label, :string, required: true
  attr :class, :any, default: nil

  def donut(assigns) do
    assigns = assign(assigns, :rows, segment_rows(assigns.segments))

    ~H"""
    <svg viewBox="0 0 36 36" class={["block size-full", @class]} role="img" aria-label={@label}>
      <circle
        cx="18"
        cy="18"
        r="15.9155"
        fill="none"
        stroke-width="3.5"
        class="stroke-(--surface-muted)"
      />
      <circle
        :for={r <- @rows}
        cx="18"
        cy="18"
        r="15.9155"
        fill="none"
        stroke-width="3.5"
        pathLength="100"
        stroke-dasharray={"#{round2(r.pct)} #{round2(100 - r.pct)}"}
        stroke-dashoffset={-round2(r.start)}
        transform="rotate(-90 18 18)"
        class={stroke_tone(r.tone)}
      >
        <title>{r.label}: {r.value}</title>
      </circle>
    </svg>
    """
  end

  @doc """
  Single bar split into segments `%{value, tone, label}`. SVG rects, values as attributes.
  """
  attr :segments, :list, required: true
  attr :label, :string, required: true
  attr :class, :any, default: nil

  def stacked_bar(assigns) do
    assigns = assign(assigns, :rows, segment_rows(assigns.segments))

    ~H"""
    <svg
      viewBox="0 0 100 1"
      preserveAspectRatio="none"
      role="img"
      aria-label={@label}
      class={["block w-full h-3 rounded-full overflow-hidden bg-(--surface-muted)", @class]}
    >
      <rect
        :for={r <- @rows}
        x={round2(r.start)}
        y="0"
        width={round2(r.pct)}
        height="1"
        class={fill_tone(r.tone)}
      >
        <title>{r.label}: {r.value}</title>
      </rect>
    </svg>
    """
  end

  defp segment_rows(segments) do
    segments = Enum.filter(segments, &(&1.value > 0))
    total = segments |> Enum.map(& &1.value) |> Enum.sum()

    {rows, _} =
      Enum.map_reduce(segments, 0.0, fn s, acc ->
        pct = if total > 0, do: s.value * 100.0 / total, else: 0.0
        {Map.merge(s, %{pct: pct, start: acc}), acc + pct}
      end)

    rows
  end

  defp round2(n), do: Float.round(n * 1.0, 2)

  defp stroke_tone(:success), do: "stroke-(--success)"
  defp stroke_tone(:info), do: "stroke-(--info)"
  defp stroke_tone(:warning), do: "stroke-(--warning)"
  defp stroke_tone(:danger), do: "stroke-(--danger)"
  defp stroke_tone(:muted), do: "stroke-(--muted)"
  defp stroke_tone(:border), do: "stroke-(--border)"
  defp stroke_tone(_), do: "stroke-(--surface-muted)"

  defp fill_tone(:success), do: "fill-(--success)"
  defp fill_tone(:info), do: "fill-(--info)"
  defp fill_tone(:warning), do: "fill-(--warning)"
  defp fill_tone(:danger), do: "fill-(--danger)"
  defp fill_tone(:muted), do: "fill-(--muted)"
  defp fill_tone(:border), do: "fill-(--border)"
  defp fill_tone(_), do: "fill-(--surface-muted)"

  @doc """
  Line chart for 0–100 values, oldest first. Pure SVG, points as an attribute (no inline style).
  Gridlines at 0, 50 and 100.
  """
  attr :values, :list, required: true
  attr :label, :string, required: true
  attr :class, :any, default: nil

  def trend_chart(assigns) do
    assigns = assign(assigns, :points, trend_points(assigns.values))

    ~H"""
    <svg
      viewBox="0 0 100 40"
      preserveAspectRatio="none"
      role="img"
      aria-label={@label}
      class={["block h-40 w-full", @class]}
    >
      <line
        :for={y <- [0, 20, 40]}
        x1="0"
        x2="100"
        y1={y}
        y2={y}
        stroke-width="1"
        vector-effect="non-scaling-stroke"
        class="stroke-(--border)"
      />
      <polyline
        :if={@points != ""}
        points={@points}
        fill="none"
        stroke-width="2"
        stroke-linejoin="round"
        vector-effect="non-scaling-stroke"
        class="stroke-(--accent-action)"
      />
    </svg>
    """
  end

  defp trend_points([]), do: ""

  defp trend_points(values) do
    n = length(values)
    step = if n > 1, do: 100 / (n - 1), else: 0

    values
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {v, i} ->
      "#{round2(i * step)},#{round2(40 - v * 0.4)}"
    end)
  end

  @doc "Section heading. Mono accent eyebrow + DM Serif title. level :h2 = section (2xl), :h3 = panel (xl)."
  attr :eyebrow, :string, default: nil
  attr :title, :string, required: true
  attr :level, :atom, default: :h2, values: [:h2, :h3]
  attr :link_label, :string, default: nil
  attr :link_navigate, :string, default: nil
  attr :class, :any, default: nil
  slot :actions

  def section_header(assigns) do
    ~H"""
    <div class={["mb-5 flex items-end justify-between gap-4", @class]}>
      <div>
        <p :if={@eyebrow} class="eyebrow">{@eyebrow}</p>
        <h2
          :if={@level == :h2}
          class={["font-display text-2xl leading-tight text-(--text-strong)", @eyebrow && "mt-2"]}
        >
          {@title}
        </h2>
        <h3
          :if={@level == :h3}
          class={["font-display text-xl leading-tight text-(--text-strong)", @eyebrow && "mt-2"]}
        >
          {@title}
        </h3>
      </div>
      <.link
        :if={@link_label && @link_navigate}
        navigate={@link_navigate}
        class="text-sm font-semibold text-(--accent-hover) hover:text-(--accent-action)"
      >
        {@link_label}
      </.link>
      <div :if={@actions != []} class="flex shrink-0 flex-wrap items-center gap-2">
        {render_slot(@actions)}
      </div>
    </div>
    """
  end

  @doc "Panel: card with section header and body. Body is an inner block."
  attr :eyebrow, :string, default: nil
  attr :title, :string, required: true
  attr :link_label, :string, default: nil
  attr :link_navigate, :string, default: nil
  attr :class, :any, default: nil
  attr :id, :string, default: nil
  slot :inner_block, required: true

  def panel(assigns) do
    ~H"""
    <section id={@id} class={["card-line p-6", @class]}>
      <.section_header
        eyebrow={@eyebrow}
        title={@title}
        level={:h3}
        link_label={@link_label}
        link_navigate={@link_navigate}
      />
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc "Status pill. Always carries a text label (never colour alone). Tones: danger, warning, success, info, neutral."
  attr :tone, :atom, default: :neutral, values: [:danger, :warning, :success, :info, :neutral]
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def status_badge(assigns) do
    ~H"""
    <span
      class={[
        "inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-xs font-semibold",
        tone_classes(@tone),
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp tone_classes(:danger), do: "bg-(--danger-soft) text-(--danger)"
  defp tone_classes(:success), do: "bg-(--success-soft) text-(--success)"
  defp tone_classes(:info), do: "bg-(--info-soft) text-(--info)"
  defp tone_classes(:warning), do: "bg-(--warning-soft) text-(--warning)"
  defp tone_classes(:neutral), do: "bg-(--surface-muted) text-(--muted)"

  @doc "Empty state: plain text with a next step. No box."
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block

  def empty_state(assigns) do
    ~H"""
    <div class={["py-8 text-center", @class]}>
      <p class="text-sm text-(--text)">{@title}</p>
      <p :if={@inner_block != []} class="mt-1 text-xs text-(--muted)">{render_slot(@inner_block)}</p>
    </div>
    """
  end

  @doc "Empty state wrapper for ad-hoc content: centred, no box (Seder: empty states are text, not boxes)."
  attr :title, :string, default: nil
  attr :class, :any, default: nil
  attr :compact, :boolean, default: false
  attr :rest, :global
  slot :inner_block, required: true

  def empty_block(assigns) do
    ~H"""
    <div
      class={[if(@compact, do: "py-2 text-sm text-(--muted)", else: "py-16 text-center"), @class]}
      {@rest}
    >
      <p :if={@title} class="font-display text-lg text-(--text-strong)">{@title}</p>
      <div :if={@inner_block != []} class={[@title && "mt-2 text-sm text-(--muted)"]}>
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  @doc "Chip for filters and tags. Neutral or active (accent-tinted). Always text; rounded 9px."
  attr :tone, :string, default: "neutral", values: ["neutral", "active"]
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def tag(assigns) do
    ~H"""
    <span
      class={[
        "inline-flex items-center gap-1.5 rounded-md border px-2 py-0.5 font-mono text-3xs",
        tag_tone(@tone),
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end

  @doc "Active filter chip: label plus a remove button. Extra attrs (events, data-*) go on the remove button."
  attr :tone, :string, default: "neutral", values: ["neutral", "active"]
  attr :label, :string, required: true
  attr :class, :any, default: nil

  attr :rest, :global,
    include: ~w(phx-click phx-value-type phx-value-id phx-value-name data-tech-chip)

  def filter_chip(assigns) do
    ~H"""
    <span class={[
      "inline-flex items-center gap-1 rounded-md border pl-2.5 pr-1 py-0.5 text-sm",
      tag_tone(@tone),
      @class
    ]}>
      {@label}
      <button
        type="button"
        aria-label={"Remove #{@label}"}
        class="inline-flex items-center justify-center size-5 rounded text-(--muted) hover:bg-(--surface-muted) hover:text-(--text-strong) transition-colors"
        {@rest}
      >
        <RavnerWeb.CoreComponents.icon name="hero-x-mark" class="size-3" />
      </button>
    </span>
    """
  end

  defp tag_tone("active"), do: "border-(--accent) bg-(--accent-soft) text-(--text-strong)"
  defp tag_tone("neutral"), do: "border-(--border-strong) bg-(--surface-raised) text-(--text)"

  @doc "Checkbox mark: 4px radius, accent fill when checked. Decorative; put it inside a labelled control."
  attr :active, :boolean, default: false
  attr :size, :atom, default: :sm, values: [:sm, :md]
  attr :class, :any, default: nil

  def checkbox_mark(assigns) do
    ~H"""
    <span
      aria-hidden="true"
      class={[
        "inline-flex shrink-0 items-center justify-center rounded-[4px] border transition-colors",
        @size == :sm && "size-3",
        @size == :md && "size-4",
        @active && "border-(--accent-action) bg-(--accent-action)",
        !@active && "border-(--border-strong) bg-(--surface-raised) group-hover:border-(--muted)",
        @class
      ]}
    >
      <RavnerWeb.CoreComponents.icon
        :if={@active}
        name="hero-check"
        class={[@size == :sm && "size-2.5", @size == :md && "size-3", "text-(--on-accent)"]}
      />
    </span>
    """
  end

  @doc "Pressed-state chip button (filters, scope toggles). Sets aria-pressed; accent tint when on."
  attr :active, :boolean, default: false
  attr :size, :atom, default: :md, values: [:md, :sm]
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def toggle(assigns) do
    ~H"""
    <button
      type="button"
      aria-pressed={to_string(@active)}
      class={[
        "group inline-flex items-center gap-1.5 rounded-md border transition-colors",
        @size == :md && "h-9 px-3 text-xs",
        @size == :sm && "btn-sm",
        @active && "border-(--accent) bg-(--accent-soft) text-(--text-strong)",
        !@active && "border-(--border-strong) text-(--muted) hover:border-(--muted)",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  @doc """
  Button. `variant`: :secondary (outline) or :primary (accent fill, one per view).
  `size`: :md (default) or :sm (toolbars, rows). Icons go in the inner block next to the text.
  """
  attr :variant, :atom, default: :secondary, values: [:secondary, :primary]
  attr :size, :atom, default: :md, values: [:md, :sm, :xs]
  attr :class, :any, default: nil

  attr :rest, :global,
    include:
      ~w(id disabled form name value phx-click phx-target phx-value-id phx-value-query phx-value-domain_id phx-value-dependency_id phx-value-service_id phx-value-value_stream_id phx-value-capability_id phx-value-code phx-value-message phx-value-action phx-value-page phx-value-lifecycle data-confirm title aria-label aria-expanded aria-pressed)

  attr :type, :string, default: "button"
  slot :inner_block, required: true

  def button(assigns) do
    ~H"""
    <button type={@type} class={[button_class(@variant, @size), @class]} {@rest}>
      {render_slot(@inner_block)}
    </button>
    """
  end

  @doc "Link styled as a button (navigate, patch or href via rest attributes)."
  attr :variant, :atom, default: :secondary, values: [:secondary, :primary]
  attr :size, :atom, default: :md, values: [:md, :sm, :xs]
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(id navigate patch href method download title aria-label)
  slot :inner_block, required: true

  def link_button(assigns) do
    ~H"""
    <.link class={[button_class(@variant, @size), @class]} {@rest}>
      {render_slot(@inner_block)}
    </.link>
    """
  end

  defp button_class(:primary, :md), do: "btn-line-filled"
  defp button_class(:primary, :sm), do: ["btn-line-filled", "btn-sm"]
  defp button_class(:secondary, :md), do: "btn-line"
  defp button_class(:secondary, :sm), do: ["btn-line", "btn-sm"]
  defp button_class(:primary, :xs), do: ["btn-line-filled", "btn-xs"]
  defp button_class(:secondary, :xs), do: ["btn-line", "btn-xs"]

  @doc "Page header: mono eyebrow, serif H1, muted lead, optional actions (right) and stats row (below)."
  attr :eyebrow, :string, default: nil
  attr :title, :string, required: true
  attr :lead, :string, default: nil
  attr :class, :any, default: nil
  slot :actions
  slot :stats

  def page_header(assigns) do
    ~H"""
    <header class={["mb-10 flex flex-col gap-6", @class]}>
      <div class="flex min-h-24 flex-wrap items-end justify-between gap-4">
        <div class="min-w-0">
          <p :if={@eyebrow} class="eyebrow">{@eyebrow}</p>
          <h1 class={["font-display text-3xl text-(--text-strong)", @eyebrow && "mt-2"]}>{@title}</h1>
          <p :if={@lead} class="mt-2 max-w-2xl text-sm text-(--muted)">{@lead}</p>
        </div>
        <div :if={@actions != []} class="flex flex-wrap items-center gap-2">
          {render_slot(@actions)}
        </div>
      </div>
      <div :if={@stats != []} class="flex min-h-14 flex-wrap items-start gap-x-10 gap-y-4">
        {render_slot(@stats)}
      </div>
    </header>
    """
  end

  @doc "Stat: serif value over a mono label. Use inside page headers or panels."
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :id, :string, default: nil
  attr :class, :any, default: nil
  slot :badge

  def stat(assigns) do
    ~H"""
    <div class={["min-w-0", @class]}>
      <div class="flex items-center gap-2">
        <p id={@id} class="font-display text-xl tabular-nums text-(--text-strong)">{@value}</p>
        {render_slot(@badge)}
      </div>
      <p class="mt-1 text-xs text-(--muted)">{@label}</p>
    </div>
    """
  end

  @doc "Collapsible block (native details). Open by default with `open`."
  attr :id, :string, required: true
  attr :open, :boolean, default: false
  attr :title, :string, required: true
  attr :meta, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def disclosure(assigns) do
    ~H"""
    <details id={@id} open={@open} class={["card-line group", @class]}>
      <summary class="flex cursor-pointer list-none items-center justify-between gap-3 px-6 py-4 select-none">
        <span class="flex min-w-0 items-baseline gap-3">
          <span class="text-sm font-semibold text-(--text-strong)">{@title}</span>
          <span :if={@meta} class="truncate text-xs text-(--muted)">{@meta}</span>
        </span>
        <RavnerWeb.CoreComponents.icon
          name="hero-chevron-down"
          class="size-4 text-(--muted) transition-transform group-open:rotate-180"
        />
      </summary>
      <div class="px-6 pb-6">
        {render_slot(@inner_block)}
      </div>
    </details>
    """
  end

  @doc "Whole card is a link (navigate). Use for list entries such as brands, organisations, projects."
  attr :navigate, :string, required: true
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def link_card(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      class={["card-line block p-6 transition-colors hover:border-(--border-strong)", @class]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc "Accent text link (inline actions such as 'Clear search' or 'Create your first brand')."
  attr :navigate, :string, default: nil
  attr :patch, :string, default: nil
  attr :href, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def text_link(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      patch={@patch}
      href={@href}
      class={[
        "text-sm font-semibold text-(--accent-hover) hover:text-(--accent-action) underline underline-offset-4",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc "Attention row: status dot with a text label, count on the right, link to the fix."
  attr :navigate, :string, required: true
  attr :label, :string, required: true
  attr :count, :integer, required: true
  attr :tone, :atom, default: :warning, values: [:warning, :danger]
  attr :class, :any, default: nil

  def attention_row(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      class={["group flex items-center justify-between gap-3 py-2", @class]}
    >
      <span class="flex min-w-0 items-center gap-3">
        <span
          class={[
            "size-2 shrink-0 rounded-full",
            @tone == :danger && "bg-(--danger)",
            @tone == :warning && "bg-(--warning)"
          ]}
          aria-hidden="true"
        >
        </span>
        <span class="truncate text-sm text-(--text) group-hover:text-(--text-strong)">{@label}</span>
      </span>
      <span class="text-sm tabular-nums text-(--text-strong)">{@count}</span>
    </.link>
    """
  end

  @doc "Link row with icon: quick links, side lists."
  attr :navigate, :string, default: nil
  attr :patch, :string, default: nil
  attr :href, :string, default: nil
  attr :icon, :string, required: true
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def link_row(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      patch={@patch}
      href={@href}
      class={[
        "flex items-center gap-3 py-2 text-sm text-(--text) transition-colors hover:text-(--text-strong)",
        @class
      ]}
      {@rest}
    >
      <RavnerWeb.CoreComponents.icon name={@icon} class="size-4 text-(--muted)" />
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc "Form checkbox. Native input (keyboard, form submit) with DS mark. Checked state styled in CSS (.checkbox-ds)."
  attr :id, :string, default: nil
  attr :name, :string, default: nil
  attr :checked, :boolean, default: false
  attr :label, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(disabled form required phx-click phx-value-id)

  def checkbox(assigns) do
    ~H"""
    <label class={["checkbox-ds", @class]}>
      <input
        :if={@name}
        type="hidden"
        name={@name}
        value="false"
        disabled={@rest[:disabled]}
        form={@rest[:form]}
      />
      <input type="checkbox" id={@id} name={@name} value="true" checked={@checked} {@rest} />
      <span class="checkbox-ds-mark" aria-hidden="true">
        <RavnerWeb.CoreComponents.icon name="hero-check" class="size-3" />
      </span>
      <span :if={@label} class="text-sm text-(--text)">{@label}</span>
    </label>
    """
  end

  @doc "Panel heading inside a box. DM Serif, roman, strong text. Use for every card/panel title."
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def panel_title(assigns) do
    ~H"""
    <h3 class={["font-display text-xl leading-tight text-(--text-strong)", @class]}>
      {render_slot(@inner_block)}
    </h3>
    """
  end

  @doc "Summary tile that also acts as a filter tab. aria-pressed marks the active one; accent tint, no fill."
  attr :id, :string, default: nil
  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :note, :string, default: nil
  attr :active, :boolean, default: false
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(phx-click phx-value-tab disabled)

  def stat_tile(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      aria-pressed={to_string(@active)}
      class={["stat-tile", @class]}
      {@rest}
    >
      <span class="flex items-center justify-between gap-3">
        <span class="eyebrow text-(--muted)">{@label}</span>
        <RavnerWeb.CoreComponents.icon name={@icon} class="size-4 text-(--muted)" />
      </span>
      <span class="mt-3 block font-display text-2xl tabular-nums text-(--text-strong)">{@value}</span>
      <span :if={@note} class="mt-1 block text-xs text-(--muted)">{@note}</span>
    </button>
    """
  end

  @doc "Select with label. Options are {label, value} tuples; optional prompt row."
  attr :id, :string, default: nil
  attr :name, :string, required: true
  attr :label, :any, default: nil
  attr :compact, :boolean, default: false
  attr :options, :list, default: []
  attr :value, :any, default: nil
  attr :prompt, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(disabled form required)

  def select(assigns) do
    ~H"""
    <div class={[!@compact && "flex min-w-[10rem] flex-col gap-1.5", @class]}>
      <label :if={@label} class="form-label" for={@id}>{@label}</label>
      <select
        id={@id}
        name={@name}
        class={[if(@compact, do: "input-line-sm pr-8", else: "input-line pr-8")]}
        aria-label={@label || @name}
        {@rest}
      >
        <option :if={@prompt} value="">{@prompt}</option>
        <option :for={{label, opt} <- @options} value={opt} selected={@value == opt}>{label}</option>
      </select>
    </div>
    """
  end

  @doc "Sidebar section: icon + accent mono label, groups related facets. Use for every sidebar group."
  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def sidebar_group(assigns) do
    ~H"""
    <div class={["space-y-4", @class]}>
      <p class="eyebrow flex items-center gap-2 text-(--accent-hover)">
        <RavnerWeb.CoreComponents.icon name={@icon} class="size-3.5" />
        {@title}
      </p>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "App navigation item. Active = accent-soft tint, strong text. Use for every sidebar link."
  attr :id, :string, default: nil
  attr :navigate, :string, default: nil
  attr :href, :string, default: nil
  attr :icon, :string, required: true
  attr :active, :boolean, default: false
  attr :rest, :global
  slot :inner_block, required: true

  def nav_item(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@navigate}
      href={@href}
      aria-current={if @active, do: "page"}
      class={[
        "flex items-center gap-2.5 rounded-md px-3 py-1.5 text-sm transition-colors",
        @active && "font-normal bg-(--accent-soft) text-(--text-strong)",
        !@active && "text-(--muted) hover:bg-(--surface-raised) hover:text-(--text-strong)"
      ]}
      {@rest}
    >
      <RavnerWeb.CoreComponents.icon
        name={@icon}
        class={["size-4 shrink-0", @active && "text-(--accent-hover)"]}
      />
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc "Collapsible sidebar section (native details). Keep one open at a time via the NavAccordion hook on the parent nav."
  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :open, :boolean, default: false
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def nav_section(assigns) do
    ~H"""
    <details class={["group", @class]} open={@open}>
      <summary class="flex items-center gap-2 px-3 pb-2 cursor-pointer list-none select-none [&::-webkit-details-marker]:hidden">
        <RavnerWeb.CoreComponents.icon name={@icon} class="size-3.5 text-(--accent-hover)" />
        <span class="eyebrow flex-1 text-(--accent-hover)">{@title}</span>
        <RavnerWeb.CoreComponents.icon
          name="hero-chevron-down"
          class="size-3 text-(--muted) transition-transform group-open:rotate-180"
        />
      </summary>
      {render_slot(@inner_block)}
    </details>
    """
  end

  @doc "Top-bar link for a single-page nav group. Active = strong text on surface tint, no colour-only state."
  attr :id, :string, default: nil
  attr :navigate, :string, default: nil
  attr :href, :string, default: nil
  attr :active, :boolean, default: false
  slot :inner_block, required: true

  def top_nav_link(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@navigate}
      href={@href}
      aria-current={if @active, do: "page"}
      class={[
        "px-3 py-2 rounded-md text-sm transition-colors",
        @active && "font-normal text-(--text-strong) bg-(--surface-muted)",
        !@active && "text-(--muted) hover:text-(--text-strong) hover:bg-(--surface-muted)"
      ]}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc "Sidebar section: mono uppercase heading and a stack of `side_nav_link`s."
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def side_nav_group(assigns) do
    ~H"""
    <div class={["space-y-2", @class]}>
      <p class="side-nav-group-title px-2.5 font-mono text-4xs uppercase tracking-widest text-(--muted)">
        {@title}
      </p>
      <nav class="space-y-0.5">
        {render_slot(@inner_block)}
      </nav>
    </div>
    """
  end

  @doc "Sidebar link. Active item is inverted (strong text on dark, background on light)."
  attr :to, :string, required: true
  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :active, :boolean, default: false

  def side_nav_link(assigns) do
    ~H"""
    <.link
      navigate={@to}
      aria-current={if @active, do: "page"}
      title={@label}
      data-label={@label}
      class={[
        "side-nav-link flex items-center gap-2 rounded-md px-2.5 py-1.5 text-xs transition-colors",
        @active && "bg-(--text-strong) font-medium text-(--bg)",
        !@active && "text-(--muted) hover:bg-(--surface-muted) hover:text-(--text-strong)"
      ]}
    >
      <RavnerWeb.CoreComponents.icon name={@icon} class="size-3.5 shrink-0 opacity-80" />
      <span class="side-nav-label truncate">{@label}</span>
    </.link>
    """
  end

  @doc "Toolbar organism: one bordered row with a start and end cluster. Wraps on narrow screens."
  attr :id, :string, default: nil
  attr :class, :any, default: nil
  slot :left
  slot :right

  def toolbar(assigns) do
    ~H"""
    <div
      id={@id}
      class={[
        "card-line flex flex-wrap items-center justify-between gap-x-6 gap-y-3 px-4 py-3",
        @class
      ]}
    >
      <div class="flex flex-wrap items-center gap-x-5 gap-y-2">{render_slot(@left)}</div>
      <div class="flex flex-wrap items-center gap-x-5 gap-y-2">{render_slot(@right)}</div>
    </div>
    """
  end

  @doc "Labelled group of toolbar controls (for toolbar start or end clusters)."
  attr :label, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def toolbar_group(assigns) do
    ~H"""
    <div class={["flex flex-wrap items-center gap-2", @class]}>
      <span :if={@label} class="text-xs text-(--muted)">{@label}</span>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "Compact term/definition list: one row per term, label left, description right on wide screens. For glossaries and help panels."
  attr :class, :any, default: nil

  slot :item, required: true do
    attr :term, :string, required: true
  end

  def definition_list(assigns) do
    ~H"""
    <dl class={["divide-y divide-(--border)", @class]}>
      <div :for={item <- @item} class="grid gap-1 py-3 sm:grid-cols-[13rem_minmax(0,1fr)] sm:gap-6">
        <dt class="text-sm font-semibold text-(--text-strong)">{item.term}</dt>
        <dd class="text-sm text-(--muted)">{render_slot(item)}</dd>
      </div>
    </dl>
    """
  end

  @doc "Initials avatar. Neutral surface by default; `active` uses the accent-soft tint for a lead or owner."
  attr :initials, :string, required: true
  attr :active, :boolean, default: false
  attr :size, :atom, default: :md, values: [:sm, :md]
  attr :class, :any, default: nil

  def avatar(assigns) do
    ~H"""
    <span
      aria-hidden="true"
      class={[
        "inline-flex shrink-0 items-center justify-center rounded-full font-semibold",
        @size == :md && "h-9 w-9 text-sm",
        @size == :sm && "h-7 w-7 text-xs",
        (@active && "bg-(--accent-soft) text-(--accent-hover)") ||
          "bg-(--surface-muted) text-(--muted)",
        @class
      ]}
    >
      {@initials}
    </span>
    """
  end

  @doc "Person row: avatar, name and meta line, optional trailing slot. Navigates when `navigate` is set."
  attr :navigate, :string, default: nil
  attr :initials, :string, required: true
  attr :name, :string, required: true
  attr :active, :boolean, default: false
  attr :class, :any, default: nil
  slot :meta
  slot :trailing

  def person_row(assigns) do
    ~H"""
    <.link
      :if={@navigate}
      navigate={@navigate}
      class={[
        "group flex items-center justify-between gap-4 transition-colors hover:bg-(--surface-muted)",
        @class
      ]}
    >
      <.person_row_body {assigns} />
    </.link>
    <div
      :if={!@navigate}
      class={["flex items-center justify-between gap-4", @class]}
    >
      <.person_row_body {assigns} />
    </div>
    """
  end

  attr :initials, :string, required: true
  attr :name, :string, required: true
  attr :active, :boolean, default: false
  slot :meta
  slot :trailing

  defp person_row_body(assigns) do
    ~H"""
    <span class="flex min-w-0 items-center gap-3">
      <.avatar initials={@initials} active={@active} />
      <span class="min-w-0">
        <span class="block truncate text-sm font-semibold text-(--text-strong) group-hover:text-(--accent-hover)">
          {@name}
        </span>
        <span :if={@meta != []} class="block truncate text-xs text-(--muted)">
          {render_slot(@meta)}
        </span>
      </span>
    </span>
    <span :if={@trailing != []} class="flex shrink-0 items-center gap-3">
      {render_slot(@trailing)}
    </span>
    """
  end

  @doc "List row: title, meta line and trailing slot, the whole row is a link. Use inside a `card` with `divide-y`."
  attr :navigate, :string, required: true
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :meta
  slot :trailing

  def list_row(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      class={[
        "group flex items-center justify-between gap-4 px-5 py-4 transition-colors hover:bg-(--surface-muted)",
        @class
      ]}
    >
      <span class="min-w-0">
        <span class="block truncate text-sm font-semibold text-(--text-strong) group-hover:text-(--accent-hover)">
          {@title}
        </span>
        <span
          :if={@meta != []}
          class="mt-0.5 flex flex-wrap items-center gap-x-2 text-xs text-(--muted)"
        >
          {render_slot(@meta)}
        </span>
      </span>
      <span :if={@trailing != []} class="flex shrink-0 items-center gap-4 text-xs text-(--muted)">
        {render_slot(@trailing)}
        <RavnerWeb.CoreComponents.icon
          name="hero-chevron-right"
          class="h-4 w-4 transition-colors group-hover:text-(--text)"
        />
      </span>
    </.link>
    """
  end

  @doc "Two-letter initials from first and last name (blank-safe)."
  def initials(first, last) do
    String.first(first || "") <> String.first(last || "")
  end

  @doc "Initials from a single display name: first letters of the first two words."
  def name_initials(name) do
    name
    |> to_string()
    |> String.split(~r/[\s@.]+/, trim: true)
    |> Enum.take(2)
    |> Enum.map_join(&String.first/1)
    |> String.upcase()
  end

  @doc """
  Settings section: title and description on the left, controls on the right. Stacks on narrow screens.
  Use for every admin settings block instead of hand-rolled card headers.
  """
  attr :title, :string, required: true
  attr :description, :string, default: nil
  attr :id, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def setting_section(assigns) do
    ~H"""
    <section
      id={@id}
      class={["card-line grid gap-6 p-6 md:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]", @class]}
    >
      <header class="min-w-0">
        <h2 class="font-display text-xl text-(--text-strong)">{@title}</h2>
        <p :if={@description} class="mt-2 text-sm text-(--muted)">{@description}</p>
      </header>
      <div class="min-w-0 space-y-4">
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  @doc "Form field: label, optional hint on the right, control in the slot, optional error line. Use for every modal and form input."
  attr :label, :string, required: true
  attr :for, :string, default: nil
  attr :hint, :string, default: nil
  attr :error, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def field(assigns) do
    ~H"""
    <div class={["flex min-w-0 flex-col gap-1.5", @class]}>
      <div class="flex items-baseline justify-between gap-3">
        <label for={@for} class="form-label">{@label}</label>
        <span :if={@hint} class="text-xs text-(--muted)">{@hint}</span>
      </div>
      {render_slot(@inner_block)}
      <p :if={@error} class="text-xs text-(--danger)">{@error}</p>
    </div>
    """
  end

  @doc "Footer row of a modal or form: secondary actions first, primary last, right aligned."
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def form_actions(assigns) do
    ~H"""
    <div class={[
      "flex flex-wrap items-center justify-end gap-2 border-t border-(--border) pt-4",
      @class
    ]}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "Label over value pair for facts and metadata. Empty values render an em dash via the inner block."
  attr :label, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def fact(assigns) do
    ~H"""
    <div class={["min-w-0", @class]}>
      <span class="form-label">{@label}</span>
      <div class="mt-1 min-w-0 break-words text-sm text-(--text-strong)">
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  @doc "Resource card: badges and actions on top, title, optional mono meta line, body and a footer with ids. For datastores, nodes, services."
  attr :id, :string, default: nil
  attr :title, :string, required: true
  attr :meta, :string, default: nil
  attr :class, :any, default: nil
  slot :badges
  slot :actions
  slot :inner_block
  slot :footer

  def resource_card(assigns) do
    ~H"""
    <RavnerWeb.DS.card id={@id} class={["flex flex-col justify-between p-5", @class]}>
      <div>
        <div class="mb-3 flex items-start justify-between gap-2">
          <div class="flex min-w-0 flex-wrap items-center gap-1.5">{render_slot(@badges)}</div>
          <div :if={@actions != []} class="flex shrink-0 items-center gap-1">
            {render_slot(@actions)}
          </div>
        </div>
        <h3 class="font-display text-lg leading-tight text-(--text-strong)">{@title}</h3>
        <p :if={@meta} class="mt-1 truncate font-mono text-xs text-(--muted)">{@meta}</p>
        <div :if={@inner_block != []} class="mt-2 text-xs text-(--muted)">
          {render_slot(@inner_block)}
        </div>
      </div>
      <div
        :if={@footer != []}
        class="mt-4 flex items-center justify-between gap-2 border-t border-(--border) pt-3 font-mono text-xs text-(--muted)"
      >
        {render_slot(@footer)}
      </div>
    </RavnerWeb.DS.card>
    """
  end

  @doc "Selectable card (single choice tile). Uses aria-pressed; selected state is accent-soft with an accent border."
  attr :id, :string, default: nil
  attr :selected, :boolean, default: false
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def choice_card(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      aria-pressed={to_string(@selected)}
      class={[
        "rounded-md border p-3 text-left transition-colors",
        @selected && "border-(--accent) bg-(--accent-soft) text-(--text-strong)",
        !@selected &&
          "border-(--border) bg-(--surface-raised) text-(--text) hover:border-(--border-strong)",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  @doc "Removable chip for a selected value. Remove button gets `remove_event` plus any phx-value-* attrs."
  attr :tone, :atom, default: :neutral, values: [:neutral, :active]
  attr :remove_event, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def chip(assigns) do
    ~H"""
    <span class={[
      "inline-flex items-center gap-1.5 rounded-md border px-2 py-1 font-mono text-xs",
      @tone == :active && "border-(--accent) bg-(--accent-soft) text-(--text-strong)",
      @tone == :neutral && "border-(--border) bg-(--surface-muted) text-(--text)",
      @class
    ]}>
      {render_slot(@inner_block)}
      <button
        :if={@remove_event}
        type="button"
        phx-click={@remove_event}
        aria-label="Remove"
        class="rounded-sm p-0.5 text-(--muted) hover:text-(--text-strong)"
        {@rest}
      >
        <RavnerWeb.CoreComponents.icon name="hero-x-mark" class="h-3 w-3" />
      </button>
    </span>
    """
  end

  @doc "Picker row: title, optional meta line and a status tag (Linked / Select). Used in repository and domain pickers."
  attr :id, :string, default: nil
  attr :selected, :boolean, default: false
  attr :label, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global
  slot :title, required: true
  slot :meta

  def select_row(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      aria-pressed={to_string(@selected)}
      class={[
        "flex w-full items-center justify-between gap-3 px-4 py-3 text-left transition-colors",
        @selected && "bg-(--surface-muted)",
        !@selected && "hover:bg-(--surface-muted)",
        @class
      ]}
      {@rest}
    >
      <span class="min-w-0">
        <span class="block truncate font-mono text-xs text-(--text-strong)">
          {render_slot(@title)}
        </span>
        <span :if={@meta != []} class="block truncate text-xs text-(--muted)">
          {render_slot(@meta)}
        </span>
      </span>
      <.tag tone={if @selected, do: "active", else: "neutral"}>{@label}</.tag>
    </button>
    """
  end
end
