# Authenticated Dashboard Overview Implementation Plan

> **For agentic workers:** Follow this plan inline in the current session; implementation is authorized. Do not commit or push.

**Goal:** Turn the authenticated `/` page into a Synergy-styled portfolio orientation view, while keeping `/dashboard` as the detailed analysis workbench. Both views use a consistent optional `under_review` scope.

**Architecture:** Keep `/` as the authenticated orientation page and `/dashboard` as the detailed authenticated workbench. Add an explicit lifecycle scope to the relevant aggregate queries and related security, uptime, and drift summaries, leaving unrelated contexts on their existing defaults. Put decision context on `/`; keep the dashboard tabs focused on detailed analysis.

**Tech Stack:** Phoenix LiveView, HEEx, Ecto queries, existing Synergy components and Tailwind CSS.

---

## File map

- `lib/ravner/domains/dashboard_stats.ex` — dashboard aggregates and denominators; apply the selected lifecycle cohort in SQL.
- `lib/ravner/domains.ex` — preserve the facade and add an optional options argument to the dashboard stats API.
- `lib/ravner/security_scans.ex` — allow the portfolio summary to use an explicit dashboard lifecycle cohort.
- `lib/ravner/uptime.ex` — allow monitored domains to be scoped for dashboard outage counts.
- `lib/ravner/domains/drift_detector.ex` — scope unacknowledged drift events used by the dashboard.
- `lib/ravner/inventory/bulk_classification.ex` — scope the domain portion of dashboard triage counts.
- `lib/ravner/inventory.ex` — preserve the Inventory facade while forwarding optional triage scope.
- `lib/ravner_web/live/dashboard_live/index.ex` — default scope, checkbox event, filtered async refresh, and summary derivation.
- `lib/ravner_web/live/dashboard_live/index.html.heex` — Detailed analysis header and scope control; keep existing tabs without duplicating the home overview.

## Task 1: Add explicit lifecycle scope to dashboard data queries

Use the dashboard cohort `[:priority, :active, :redirect_internal, :redirect_external]`; append `:under_review` only when requested. Never include `:placeholder`, `:deprecated`, `:decommissioned`, or `:abandoned`.

- Add `DashboardStats.get(opts \\ [])`, derive the caller-provided `lifecycle_states` once, and pass it into every domain-based aggregate: totals/lifecycle list, HTTP, SSL, expiry alerts, registration, infrastructure, governance, top domains/subdomains, and scan freshness. Keep the existing no-options behaviour for non-dashboard callers.
- Ensure joins count only metadata attached to selected domain states. Recompute every denominator from that same cohort.
- Keep unrelated callers compatible through default arguments; dashboard callers explicitly use the new scope.
- Add `Domains.dashboard_stats(opts \\ [])` as a stable context facade while preserving zero-argument callers.
- Extend the portfolio security summary to accept an explicit scannable state list; pass only selected states supported by security scanning.
- Extend uptime monitor listing and drift-event listing with optional lifecycle state filters. Preserve current defaults for non-dashboard callers.
- Extend triage summary with optional lifecycle states for unassigned domains; keep project/application/repository governance counts intact.

## Task 2: Wire the scope control through the authenticated LiveView

- Assign `include_under_review: false` on mount.
- Add a `toggle_scope` event that accepts the checkbox value, updates the assign, and refreshes the dashboard and security summary using the selected cohort.
- Pass the same cohort to dashboard statistics, security summary, monitored-domain outage count, and drift events.
- Keep current-scope actor use, route access, and editor/admin authorization unchanged.
- Derive critical application count and owner coverage from active/priority applications; do not include retired application lifecycle states. Keep domain-based risk metrics scoped to the selected domain cohort.
- Include only active and priority applications by default; include application `under_review` only when the checkbox is enabled.
- Refresh a loaded uptime tab when its cohort changes.
- Do not use global risk snapshots as a cohort-filtered chart. Remove the global risk-trend chart from `/dashboard` until cohort-correct history is available; keep current filtered severity distribution in the security detail tab.

## Task 3: Rework the authenticated home page and keep dashboard details focused

- Improve the authenticated `/` Command Center with concise operational health, active application criticality, and owner-accountability context.
- Add an accessible, uniquely identified checkbox labelled `Include under investigation`, unchecked by default. Explain that placeholder and retired states are excluded.
- Keep the home page focused on current operational health and business context: active domains, uptime, HTTP/SSL/security signals, active application criticality, and owner accountability.
- Keep the existing attention and navigation panels as the route into detailed work areas.
- Use neutral Synergy surfaces, editorial typography, hairline dividers, and restrained semantic status tones. Avoid decorative charts and sample values.
- Keep `/dashboard` tabs focused on detailed analysis, preserve its loading/error states and role-gated controls, and retain only the optional lifecycle scope control above the tabs.
- Keep `under_review` out of every dashboard chart by default, including security detail; remove the global historical snapshot chart because it cannot match the selected cohort.

## Task 4: Validate the finished implementation

- Run `mix precommit` as required by the repository instructions and resolve any reported issues.
- Review that all dashboard query scopes match the selected lifecycle cohort, and that toggling `under_review` refreshes every affected aggregate without changing dashboard tab state.
- Inspect the rendered HEEx structure for the approved Synergy layout and ensure all links and the scope control have stable DOM IDs.
- Confirm the final diff contains only the intended dashboard, aggregate, and documentation changes; do not commit or push.

## Self-review against the approved design

- Authenticated home page presents operational and business context: Task 3.
- Synergy editorial/hairline visual language: Task 3.
- Placeholder and retired lifecycle exclusion, query-level: Task 1.
- `under_review` off by default and consistent opt-in: Tasks 1–2.
- No misleading historical chart for unscoped snapshots: Task 2.
- Existing detail tabs and authorization preserved: Tasks 2–3.
- No sample data in implementation: Task 3.
