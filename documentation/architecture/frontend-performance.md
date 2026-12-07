# Frontend Performance & Responsiveness Guide

This document tracks Ravner's frontend performance posture, concrete bottlenecks identified after the `v0.20.0` Synergy Design System release, and the engineering patterns required to keep LiveView interactions fast and responsive.

See also: [ADR 0011: Frontend Responsiveness, Live Navigation & Async Loading](adr/0011-frontend-responsiveness-live-navigation-and-async-loading.md).

---

## 1. Baseline Assessment (v0.20.0)

### Strengths
- **Lean JavaScript footprint**: `assets/js/app.js` bundles `phoenix_live_view`, `topbar`, `CsvDownload`, and colocated hooks (~312 KB uncompressed dev bundle, no SPA runtime overhead).
- **Zero dark-mode FOUC**: An inline pre-paint script in `root.html.heex` applies `.dark` before first paint.
- **Streamed large collections**: LiveView `stream/3` is active on `AdminLive.Repositories`, `DomainLive.Index`, `OwnershipLive.ApplicationShow` (audit trail), and `AdminLive.TelemetryLive`.
- **Debounced inputs**: `phx-debounce` is applied on 9 search/filter inputs.

### Identified Bottlenecks

| Priority | Bottleneck | Current State | Target Pattern |
|---|---|---|---|
| **P1** *(Done)* | Top navbar triggers full HTTP reloads | Moved navbar to `Layouts.app`, tracked `@current_path` in `UserAuth`, switched LiveView links to `navigate=` (`test/ravner_web/live/navigation_test.exs`) | Keep `href=` only for controller/external endpoints |
| **P2** *(Done)* | Doubled synchronous queries in `mount/3` | `DashboardLive.Index` now uses `assign_async/3` (`:dashboard`, `:security_summary`) with Synergy skeletons + lazy `:uptime_summary` on tab select; `DomainLive.Index` skips static-phase inventory lists | Extend `assign_async` to any future heavy aggregation mounts |
| **P3** *(Done)* | Render-blocking font cascade | Self-hosted Lato `.woff2` (`300`, `400`, `700` — latin + latin-ext, ~51 KB total) in `priv/static/fonts/` with `font-display: swap` + `<link rel="preload">` for `lato-400-latin.woff2` | Zero external font requests |
| **P4** *(Done)* | Server RTT on pure UI toggles & PubSub churn | `synergy_modal/1` uses `JS.hide` + `JS.push` for 0 ms dismiss across all 44 modals; `DomainLive.Index` (350 ms) and `DomainLive.Show` (250 ms) coalesce PubSub scan broadcasts | Keep new overlays on `synergy_modal/1` and coalesce bursty PubSub events |

---

## 2. LiveView Responsiveness Rules

1. **Prefer `navigate=` over `href=` for LiveView routes**: Only use `href=` for controller endpoints (`/users/log-out`, `/admin/unmasquerade`, `/api/swagger-ui`, file exports) or intentional cross-session reloads.
2. **Avoid heavy synchronous DB work in `mount/3`**: Because LiveView invokes `mount/3` twice (static HTTP + WebSocket connect), expensive aggregations must use `assign_async/3` or be deferred until `connected?(socket)` / tab activation.
3. **Never block first paint on external CSS `@import`**: Fonts must be self-hosted (`.woff2` + `font-display: swap`) or preconnected with minimal weight subsets.
4. **Use `Phoenix.LiveView.JS` for purely visual feedback**: Local toggles, popovers, and modal exit transitions should respond on the client in 0 ms without waiting for a WebSocket round-trip.
5. **Keep PubSub updates surgical**: When handling scan progress or status broadcasts, prefer `stream_insert/3` on the affected item or coalesced timers instead of re-querying entire lists on every event.
6. **Verify async views in tests**: Use `Phoenix.LiveViewTest.render_async/1` when testing views that adopt `assign_async/3`.
