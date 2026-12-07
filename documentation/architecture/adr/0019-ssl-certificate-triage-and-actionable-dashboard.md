# 19. Noise-Free SSL Certificate Triage & Actionable Portfolio Dashboard

Date: 2026-12-07

## Status
Accepted (Implementation on `feature/ssl-triage-and-actionable-dashboard`)

## Context
Two high-visibility operational surfaces suffered from low signal-to-noise ratio:

1. **SSL Certificates Overview (`/admin/certificates`)**:
   - Displayed every domain with a captured `ssl_valid_until` in a single unfiltered table, mixing critical apex/`www` storefronts with noisy infrastructure subdomains (`mx.*`, `mail.*`, `autodiscover.*`).
   - Provided no scope switcher, expiry bucket filter, search bar, or inline domain lifecycle controls (`deprecated` / `abandoned`), forcing operators to open each noisy domain individually to silence it.
   - Remained outside `<Layouts.admin_shell>`, breaking Admin navigation consistency.
2. **Portfolio Dashboard (`/dashboard`)**:
   - `Domains.DashboardStats.get_ssl_stats/1` aggregated `domain_metadata` without joining `domains`, causing `deprecated`, `abandoned`, and technical subdomains to inflate expired SSL counts.
   - Lacked an immediate top-level **Action Center** surfacing active outages, primary SSL expirations, critical threats, unclassified orphan assets, and critical application ownership readiness.

## Decision

1. **Primary SSL Scope Definition (`Apex, www & Priority`)**:
   - Define the default operational SSL monitoring scope as domains in operational lifecycle states (`:priority`, `:active`, `:under_review`) where:
     - `parent_domain_id IS NULL` (apex domain), OR
     - `name LIKE 'www.%'`, OR
     - `lifecycle_state == :priority` (explicitly promoted critical subdomains such as `api.*` or `shop.*`).
   - Exclude `:deprecated` and `:abandoned` domains from both default `/admin/certificates` views and `DashboardStats.get_ssl_stats/1`.

2. **Actionable `/admin/certificates` Triage Workbench**:
   - Wrap `/admin/certificates` in `<Layouts.admin_shell>`.
   - Default to the **Primary (`Apex, www & Priority`)** scope with one-click switching to **Subdomains** or **All Operational**, plus an opt-in **Include deprecated/abandoned** toggle.
   - Add search (domain name or issuer) and expiry status filters (`All`, `Attention (Expired / <= 14d)`, `Expired`, `<= 14d`, `<= 30d`, `Healthy`) with URL query support (`?status=attention`).
   - Add inline **Lifecycle** controls per row (Ash-audited via `Domains.update_domain/3` with `actor`): a lifecycle select dropdown plus a 1-click **Deprecate** action to immediately retire noisy or dead domains.
   - Scope `Scan Expired` and `Scan Expiring <= 30d` to the currently filtered view.

3. **Actionable Portfolio Dashboard (`/dashboard`)**:
   - Fix `DashboardStats.get_ssl_stats/1` to aggregate strictly over operational Primary (`Apex, www & Priority`) domains.
   - Add a top **Needs Attention** 4-card Action Center (`Active Outages`, `SSL Attention`, `Critical Threats`, `Unclassified Assets`) with direct deep links into `/uptime`, `/admin/certificates?status=attention`, the Security tab, and `/admin/triage`.
   - Add a **Critical Applications & Ownership Readiness** panel highlighting `mission_critical` and `tier_1` applications and flagging missing `Technical Owner`, `Project`, or `Hosting` assignments.
   - Add quick-action links in the Dashboard header (`Register Application`, `Asset Triage`, `SSL Certificates`).

## Consequences
- Operators immediately see actionable primary SSL expirations instead of `mx.*` noise, while retaining 1-click access to all subdomains when needed.
- Retiring dead domains from SSL monitoring takes one click with full `AshPaperTrail` audit history.
- Dashboard KPIs accurately reflect operational risk and guide operators directly to remediation workflows.
