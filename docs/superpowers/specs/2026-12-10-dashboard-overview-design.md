# Dashboard overview redesign

## Purpose

Make the authenticated home page at `/` more useful for business decisions. It should surface the operational issues that matter to critical services first, then show the shape and quality of the active domain portfolio. The interface follows Ravner's Synergy design system: editorial typography, neutral surfaces, hairline dividers, restrained semantic colour, and minimal line-art accents.

## Audience and decisions

The authenticated home page serves as an orientation surface: it should quickly answer:

1. Which mission-critical or Tier 1 services need attention now?
2. What is changing in portfolio risk and service availability?
3. How complete and current is the active domain inventory?

Editor-only actions remain governed by existing route and authorization rules.

## Page structure

1. **Portfolio header** — welcome, the business purpose of the page, and the active portfolio scope.
2. **Portfolio scope control** — an unchecked-by-default `Include under investigation` checkbox.
3. **Health indicators** — active domain inventory, uptime, HTTP, SSL, and security/accessibility signals.
4. **Business context** — active applications, mission-critical/Tier 1 mix, and critical services without a technical owner.
5. **Attention and next steps** — current outage, SSL, security, and governance signals beside direct navigation to detailed work areas.
5. The `/dashboard` route remains a separate analysis workbench with its existing risk, governance, infrastructure, security, and uptime tabs. It gets only the shared lifecycle scope control, not a duplicate orientation overview.

The visual reference is the Synergy v3 browser mockup in `.superpowers/brainstorm/13817-1796908710/content/dashboard-synergy-v3.html`. Its figures and example domain names are illustrative only.

## Portfolio scope and lifecycle rules

All home-page KPIs and domain-based data use a consistent lifecycle cohort:

- Exclude `placeholder` domains at all times.
- Exclude retired states (`deprecated`, `decommissioned`, and `abandoned`) at all times.
- Exclude `under_review` by default.
- When `Include under investigation` is checked, include `under_review` records consistently in all affected metrics and charts; indicate that scope in the UI.
- Continue to include other operational states supported by the domain model, including priority, active, and business-relevant redirects, subject to each metric's existing business definition.
- For application counts and criticality mix, include `active` and `priority` applications by default; include application `under_review` only when the same checkbox is checked. Keep planned and retired applications out of operational KPIs.

Archived and placeholder records must not appear as home-page alerts or action items. The home page should not show a retired lifecycle breakdown. This is a reporting scope rule and does not change the underlying inventory records or their availability on dedicated inventory views.

Domain metadata, security findings, uptime, scan freshness, drift events, and domain triage counts must follow the same selected domain cohort wherever they contribute to an overview metric. Application ownership counts must follow the selected application lifecycle cohort. If an existing aggregate snapshot cannot be accurately recalculated for the selected cohort, do not present it as if it were filtered; use a current filtered severity distribution or omit that trend until cohort-correct history is available.

## Visual and interaction design

- Use existing Synergy components and tokens, with Lato typography, neutral palette, hairline separators, and compact labels.
- Reserve semantic colour for actionable risk states; avoid decorative colour palettes.
- Use line/bar charts only when the time series, denominator, cohort, and business meaning are clear. The overview uses portfolio coverage/criticality; the security detail shows the current filtered severity distribution. Do not show historical risk snapshots until they are cohort-correct.
- The scope checkbox is keyboard accessible and has a visible label. Toggling it refreshes the affected home-page values and the detailed dashboard values.
- Keep direct links from attention signals to the relevant domain, application, uptime, triage, or dashboard detail.
- Provide loading, empty, and unavailable states in the same visual language.
- Respect light and dark mode and responsive layout.

## Data and implementation boundaries

The home page and dashboard are read-oriented reporting surfaces. Keep bulk/runtime paths on Ecto and existing service boundaries. Reuse existing contexts for application, security, uptime, triage, and risk data; add lifecycle filters to the aggregate queries that currently count all states. Do not move high-volume scan or evidence ingestion through Ash.

The filter must be applied in the data queries, not only used to hide chart labels. Derive counts and denominators from the selected cohort so the interface cannot imply a misleading percentage. Keep scope explicit in metric labels or supporting text.

## Acceptance criteria

- The authenticated `/` page leads with operational health and business context, then directs users to the relevant detailed work areas.
- No placeholder, deprecated, decommissioned, or abandoned domain contributes to home-page or dashboard metrics, denominators, trends, charts, or action items.
- Planned, deprecated, and decommissioned applications do not contribute to operational application KPIs or the criticality mix.
- `under_review` is excluded by default; one checkbox includes it consistently across the home page and dashboard.
- Risk and coverage visuals use a stable, explained cohort and a useful time window.
- Existing authenticated access and role-gated actions retain their current authorization behavior.
- Loading, empty, error/unavailable, mobile, and dark-mode states are considered in the implemented view.
- All visible data comes from application data; mockup sample values do not ship.

## Open design note

The checkbox is scoped to the current page view and defaults off on a fresh page visit. Persistent user preference can be added later if users request it.
