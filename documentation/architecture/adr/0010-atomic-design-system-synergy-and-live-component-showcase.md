# 10. Atomic Design System ("Synergy") & Live In-App Component Showcase

Date: 2026-12-06

## Status
Accepted (Implementation on `feature/design-system-synergy`)

### Implementation status (2026-12-07)

| Decision | Status | Notes |
| --- | --- | --- |
| 1. Preserve look & feel | Done | Moved panel markup is unchanged; only overlay shells were rewritten on `synergy_modal`. |
| 2. Tokens | Done | Every `text-[8px]` / `text-[9px]` / `text-[10px]` / `text-[11px]` class under `lib/ravner_web` was replaced by a token. A `--text-4xs` (9px) token was added so the former 9px and 8px text keeps its size instead of growing. One `text-[13px]` mono repository name is kept on purpose: it is not a micro-font. |
| 3. Components | Done | All atoms, molecules (including `synergy_filter_bar/1`), and organisms are implemented. `synergy_filter_bar/1` is used by the admin repositories and people inventories and by the ownership pages (compact density); the `/domains` search stays custom (see `design-system.md` §4). |
| 4. Showcase | Done | `/admin/design-system` renders every primitive live and is covered by `design_system_test.exs`. |
| 5. Template migration | Done | The four views are split into tab panel and modal components (see `design-system.md` §4). Streams are used for the admin repository inventory and the application audit trail; the per-project team/repository/domain lists stay plain assigns. |

Remaining work is tracked as follow-up issues in Beads.

## Context
An audit of `assets/css/app.css` and `lib/ravner_web/` at `v0.19.3` revealed a sharp gap between Ravner's visual identity and its template implementation:

- **Cohesive visual identity**: 100% `neutral-*` gray scale, crisp hairline borders (`.card-line`, `.btn-line`, `.btn-line-filled`, `.input-line`, `.table-line`), `Lato` typography, and `.dark` mode support.
- **Severe inline Tailwind duplication ("inline slop")**:
  - `@theme` in `assets/css/app.css` defined only 1 token (`--font-weight-light: 400`), forcing 5,500+ raw `neutral-*` + `dark:*` repetitions across templates.
  - 829 arbitrary micro-font classes (`text-[10px]`: 504×, `text-[11px]`: 183×, `text-[9px]`: 137×, `text-[8px]`: 4×).
  - 7 of 12 components in `CoreComponents` (`<.badge>`, `<.status_pill>`, `<.card_header>`, `<.form_label>`, `<.button>`, `<.table>`, `<.header>`, `<.list>`) had **zero** usages while templates hand-rolled inline equivalents.
  - 16 hand-rolled modal overlays (`fixed inset-0 ...`) with no shared `<.modal>` primitive.
  - Fragmented semantic colors (`emerald` vs `green`, `amber` vs `yellow`, `red` vs `rose`).
  - Oversized HEEx templates (`project_show` 1,854 LOC, `application_show` 1,514 LOC, `repositories` 1,311 LOC, `dashboard` 1,253 LOC).
  - Zero design system documentation and no interactive component preview.

Introducing an external JS storybook tool (Storybook / Ladle) would add a second build pipeline and diverge from server-rendered Phoenix HEEx components.

---

## Decision

1. **Preserve Existing Look & Feel**:
   - Synergy codifies Ravner's existing editorial/hairline visual language without redesigning the UI or causing visual regressions.
2. **Semantic Design Tokens in `@theme` (`assets/css/app.css`)**:
   - Define canonical micro-typography tokens (`--text-2xs: 0.6875rem`, `--text-3xs: 0.625rem`), semantic surface/border/text CSS custom properties (light + `.dark`), and canonical semantic status tones (`success` = `emerald`, `warning` = `amber`, `danger` = `red`, `info` = `blue`, `neutral` = `neutral`).
3. **Atomic Design Component Architecture (`lib/ravner_web/components/synergy/`)**:
   - **Atoms** (`RavnerWeb.Components.Synergy.Atoms`): `synergy_badge/1`, `synergy_pill/1`, `synergy_button/1`, `synergy_section_label/1`, `synergy_kbd/1`.
   - **Molecules** (`RavnerWeb.Components.Synergy.Molecules`): `synergy_stat_card/1`, `synergy_empty_state/1`, `synergy_tab_bar/1`, `synergy_filter_bar/1`, `synergy_key_value/1`.
   - **Organisms** (`RavnerWeb.Components.Synergy.Organisms`): `synergy_section_card/1`, `synergy_modal/1`, `synergy_page_header/1`, `synergy_data_table/1`.
   - Imported globally via `RavnerWeb.html_helpers/0` so every LiveView and component has zero-ceremony access without breaking existing `CoreComponents` imports.
4. **Native LiveView Showcase (`/admin/design-system`)**:
   - Mount `RavnerWeb.AdminLive.DesignSystem` in `scope "/admin"` (`live_session :admin`, behind `:require_authenticated_user` + `:require_admin`).
   - Provide interactive Atomic Design tabs (`Tokens`, `Atoms`, `Molecules`, `Organisms`) rendering the real HEEx components live, including interactive modal open/close, tab switching, badge/status matrices, and dark/light mode inspection — with zero extra JS dependencies and full `Phoenix.LiveViewTest` coverage.
5. **Incremental Migration of Oversized HEEx Templates (`ravner-base-fw1`)**:
   - Refactor `project_show`, `application_show`, `repositories`, and `dashboard` to compose Synergy organisms/molecules and focused domain sub-components, adopting LiveView `stream/3` where appropriate.

---

## Consequences

### Positive
- Single source of truth for UI primitives rendered directly by Phoenix (no Storybook/Ladle drift).
- New features and refactored views eliminate inline modal/card/badge boilerplate and arbitrary `text-[*px]` classes.
- Documented contract in `documentation/architecture/design-system.md` makes visual consistency enforceable in code reviews and AI-assisted development.

### Constraining
- New UI modals, stat cards, empty states, and section cards should use Synergy primitives rather than hand-rolled `fixed inset-0` / inline `border-neutral-200 dark:border-neutral-700` markup.
- All Synergy components must maintain both light and `.dark` parity and pass `mix precommit` cleanly.
