# Ravner Design System ("Synergy")

Ravner uses an **Atomic Design** component architecture built directly on Phoenix
HEEx function components and Tailwind CSS v4 (`assets/css/app.css`), preserving
Ravner's minimalist **editorial / hairline** aesthetic in both light and dark modes.

> Live interactive catalog (admins only): `/admin/design-system`

---

## 1. Design Tokens (`assets/css/app.css`)

### Palette
- **Neutral scale**: `neutral-*` exclusively (never mix `zinc`, `slate`, `gray`, or `stone`).
- **Semantic status tones** (canonical mapping):
  - `:neutral` — `neutral`
  - `:info` — `blue`
  - `:success` — `emerald` (prefer over `green`)
  - `:warning` — `amber` (prefer over `yellow`)
  - `:danger` — `red` (prefer over `rose`)
  - `:accent` — `purple` / `indigo` (governance/admin roles)

### Semantic CSS Variables (`:root` & `.dark`)
- Surfaces: `--synergy-surface-page`, `--synergy-surface-card`, `--synergy-surface-subtle`
- Borders: `--synergy-border-subtle`, `--synergy-border-default`, `--synergy-border-strong`
- Text: `--synergy-text-primary`, `--synergy-text-secondary`, `--synergy-text-muted`

### Typography Scale (`@theme`)
- Font family: `Lato` (`font-sans`), monospace for IDs/hashes/IPs (`font-mono`).
- Micro-typography tokens (replace raw `text-[9px]` / `text-[10px]` / `text-[11px]`):
  - `text-3xs` (`10px` / `0.625rem`) — uppercase eyebrows, table headers, micro-badges
  - `text-2xs` (`11px` / `0.6875rem`) — secondary metadata, helper text, compact badges
  - `text-xs` (`12px`), `text-sm` (`14px`), `text-base` (`16px`), `text-2xl` (`24px`, `font-light tracking-tight` page titles)

---

## 2. Atomic Hierarchy (`lib/ravner_web/components/synergy/`)

All Synergy components are imported automatically via `RavnerWeb.html_helpers/0`.

### Atoms (`RavnerWeb.Components.Synergy.Atoms`)
Lowest-level indivisible UI primitives:
- `<.synergy_badge tone={:neutral | :info | :success | :warning | :danger | :accent} size={:xs | :sm}>`
- `<.synergy_pill tone={...} dot={true | false}>`
- `<.synergy_button variant={:line | :filled | :ghost | :danger} size={:xs | :sm | :md}>`
- `<.synergy_section_label>` — uppercase tracking-wider eyebrow label
- `<.synergy_kbd>` — keyboard shortcut / monospace chip

### Molecules (`RavnerWeb.Components.Synergy.Molecules`)
Focused combinations of atoms:
- `<.synergy_stat_card label="..." value="..." tone={...} hint="...">` — KPI metric tile
- `<.synergy_empty_state icon="hero-..." title="..." description="...">` — standardized empty list state with optional `:actions` slot
- `<.synergy_tab_bar tabs={[...]} active={...} event="set_tab">` — segmented tab switcher
- `<.synergy_key_value label="..." value="..." mono={true | false}>` — detail metadata row

### Organisms (`RavnerWeb.Components.Synergy.Organisms`)
Complete structural sections and overlays:
- `<.synergy_page_header title="..." subtitle="..." eyebrow="...">` with `:actions` and `:back` slots
- `<.synergy_section_card title="..." subtitle="...">` with `:actions` slot (replaces hand-rolled `.card-line` headers)
- `<.synergy_modal id="..." show={@show} title="..." on_close="..." size={:sm | :md | :lg | :xl}>` with `:footer` slot (replaces hand-rolled `fixed inset-0` overlays)
- `<.synergy_data_table id="..." rows={...}>` — hairline `.table-line` wrapper with stream-ready `phx-update` support

---

## 3. Rules for New & Refactored Views
1. **No hand-rolled modals**: Always use `<.synergy_modal>` instead of `fixed inset-0 z-50 ...`.
2. **No arbitrary micro-font classes**: Use `text-3xs` / `text-2xs` / `.section-label` instead of `text-[10px]` / `text-[11px]`.
3. **Canonical semantic tones**: Use `:success` (`emerald`), `:warning` (`amber`), `:danger` (`red`), `:info` (`blue`).
4. **LiveView streams for large tables**: Use `stream/3` + `phx-update="stream"` for unbounded or filterable collections.
5. **Document new primitives**: Any new Synergy component must be added to `/admin/design-system` (`RavnerWeb.AdminLive.DesignSystem`) and covered by `design_system_test.exs`.
