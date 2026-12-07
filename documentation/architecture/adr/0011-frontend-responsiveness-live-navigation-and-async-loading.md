# 11. Frontend Responsiveness: LiveView Navigation, Async Data Loading & Asset Optimization

Date: 2026-12-07

## Status
Accepted (In Progress on `feature/frontend-responsiveness` — P1–P2 Done, P3–P4 Pending)

## Context
Following the completion of the Synergy Design System and template modularization in `v0.20.0` (ADR 0010), an architectural audit of frontend responsiveness and perceived interaction latency in `lib/ravner_web/` and `assets/` identified four high-impact bottlenecks despite an otherwise lean LiveView stack (no heavy SPA framework, ~312 KB uncompressed dev JS bundle, `stream/3` on 4 large collections, 9 `phx-debounce` inputs):

1. **Full-page reloads on all top-level navigation (`href=` instead of `navigate=`)**:
   - `lib/ravner_web/components/layouts/root.html.heex` renders the entire top navigation bar (~25 links) using `<.link href={~p"..."}>` and `@conn.request_path`.
   - Every navigation click tears down the active LiveView WebSocket, triggers a full HTTP round-trip, re-parses HTML/CSS/JS, re-establishes the WebSocket, and executes `mount/3` twice (static HTTP render + connected WebSocket mount).
2. **Synchronous, doubled heavy queries in `mount/3` (0 usages of `assign_async/3` or `start_async/3`)**:
   - `DashboardLive.Index.mount/3` synchronously executes `Domains.dashboard_stats()`, `build_uptime_summary()`, and `SecurityScans.portfolio_security_summary()` for all three tabs upfront, twice (static + connected), even though only the `"risks"` tab is visible initially.
   - `DomainLive.Index.mount/3` synchronously queries `list_brands`, `list_organizations`, and `list_projects` in both mount phases.
3. **Render-blocking Google Fonts `@import` in `assets/css/app.css`**:
   - `@import url('https://fonts.googleapis.com/css2?family=Lato:ital,wght@0,100;0,300;0,400;0,700;0,900;1,100;1,300;1,400;1,700;1,900&display=swap')` loads 10 font variants via a chained CSS `@import` with no `<link rel="preconnect">`, delaying FCP/LCP.
4. **Server round-trips for pure UI state transitions (`Phoenix.LiveView.JS`)**:
   - `JS.show/hide/toggle` are unused outside `CoreComponents` flash alerts. Purely visual transitions (e.g., already-loaded tab switching, detail popovers, local collapsible panels) pay a full WebSocket RTT on every click.

## Decision

We will systematically optimize frontend responsiveness in four prioritized phases while preserving Ravner's minimalist look & feel and strict RBAC/router guarantees:

1. **LiveView SPA-style Navigation (`Layouts.app` + `<.link navigate={...}>`)**:
   - Move the authenticated top navigation bar from `root.html.heex` into `Layouts.app` (keeping `root.html.heex` minimal: `<head>`, dark-mode pre-paint script, and `@inner_content`).
   - Track `@current_path` via a lightweight `on_mount` hook (`attach_hook(:current_path, :handle_params, ...)`) so active navigation states update accurately across live transitions.
   - Use `<.link navigate={~p"..."}>` for LiveView routes within the same `live_session` (while keeping `href=` for controller routes such as `/users/log-out`, `/admin/unmasquerade`, and `/api/swagger-ui`).
   - Respect `live_session` boundaries (`:public`, `:authenticated`, `:admin_governance`, `:admin`): cross-session navigation continues to perform a safe full-page transition as enforced by Phoenix LiveView security.
2. **Non-Blocking Data Loading (`assign_async/3`) & Lazy Tabs**:
   - Use `assign_async/3` for heavy portfolio aggregations (`DashboardLive.Index` stats, uptime summary, security posture) with Synergy skeleton/loading states, eliminating blocked initial renders and redundant static-phase aggregation queries.
   - Load inactive tab data lazily on first tab activation rather than eagerly in `mount/3`.
   - Guard connected-only work and review heavy `mount/3` preloads (e.g. `DomainLive.Index`, `OwnershipLive.ProjectShow`, `OwnershipLive.ApplicationShow`).
3. **Zero-Cascade Typography Loading**:
   - Eliminate the render-blocking `@import url('https://fonts.googleapis.com/...')` in `assets/css/app.css`.
   - Self-host only the actively used `Lato` `.woff2` weights (`300`, `400`, `700` + `font-display: swap`) in `priv/static/fonts/` (or preload with `<link rel="preconnect">` if external hosting is retained).
4. **Optimistic / Client-Side UI Transitions (`Phoenix.LiveView.JS`) & PubSub Throttling**:
   - Use `Phoenix.LiveView.JS` commands for instant visual feedback on purely local UI toggles (drawers, popovers, already-loaded tabs, modal close transitions) while keeping server state synchronized where needed.
   - Audit high-frequency `handle_info` PubSub handlers (e.g. during active domain/security scans) to prefer targeted `stream_insert/3` updates or debounced refreshes over full list reloads.

## Consequences

### Positive
- Navigation between LiveViews in the same `live_session` drops from ~300–600 ms full reloads to ~30–80 ms WebSocket diffs, keeping socket state alive.
- Faster TTFB, FCP, and LCP on heavy dashboards and inventory views; significantly reduced DB load from eliminating doubled `mount/3` aggregations.
- Eliminates external font waterfall and third-party network dependency on initial paint.
- Snappier perceived interaction latency (INP) on common UI controls.

### Trade-offs & Guardrails
- Moving the navbar into `Layouts.app` requires ensuring controller-rendered views (e.g. login/settings) still render the appropriate shell without breaking `@current_scope` or existing LiveView tests.
- `assign_async/3` introduces explicit loading/error states that must be handled cleanly in HEEx (`<.async_result>`) and covered by `render_async/1` in LiveView tests.
- All changes must pass `mix precommit` with zero regressions.
