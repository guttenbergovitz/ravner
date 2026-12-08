# 24. Governance & Ownership UX Overhaul and Compliance Control Drill-Down

Date: 2026-12-08

## Status
Accepted (Implementation on `feature/v0.34-governance-and-ownership-ux-overhaul`)

## Context
Between `v0.25.0` and `v0.33.0`, Ravner added substantial governance capabilities — Digital Landscape (BDAT), Delivery & PM Hierarchy, Application Topology & Readiness Gaps, Asset Triage, Renewal Calendar, Risk Exceptions, Executive Report, and Evidence-Based Compliance Readiness.

An end-to-end UX audit of the Governance and Ownership interfaces revealed six structural friction points:
1. **Fragmented Governance Navigation**: Top-bar `Governance` dropdown only listed 3 legacy Ownership routes while newer governance workflows (`Compliance Readiness`, `Risk Exceptions`, `Renewal Calendar`, `Executive Report`) were buried exclusively under `Admin` (invisible to `:editor` users despite router access). Furthermore, `/ownership/*` sub-navigation tabs were copy-pasted across templates and drifted (`Asset Triage` disappeared on Landscape and Delivery).
2. **Permanent Onboarding Banners**: Large static explanation cards on `/ownership`, `/ownership/delivery`, and `/ownership/projects/:id` pushed real operational data below the fold on every visit.
3. **Digital Landscape Filtering & Density**: `/ownership/landscape` stacked two tab bars plus 11 inline type buttons while lacking governance-critical filters (`Missing Owner`, `Agency Custody`, `Undocumented`) and a scannable compact table view for larger portfolios.
4. **ApplicationShow Tab Overflow & Hidden Readiness Gaps**: 9 horizontal tabs lacked horizontal scroll handling, two competing edit buttons (`Edit Application` and `Quick Edit`) confused operators, and `Readiness Gaps` were only visible inside the `Topology Map` tab rather than surfaced on `Overview`.
5. **Unsearchable Ownership Tree**: `/ownership` (Brands & Organizations) lacked a live search filter and a `Only with gaps` toggle for quickly locating projects missing teams or applications.
6. **Summary-Only Compliance Controls**: `/admin/compliance` displayed aggregate evidence text per control without an inline drill-down listing the exact offending assets with 1-click remediation links.

## Decision
Implement a cohesive six-part UX/UI overhaul (zero schema changes, preserving the Hybrid Architecture Stop Line):

1. **Unified Governance Navigation & Shared Ownership Tabs (`ravner-base-cls`)**:
   - Group `Governance` dropdown in `Layouts` into **Ownership & Architecture** (`Digital Landscape`, `Brands & Organizations`, `Delivery Hierarchy`) and **Compliance & Risk** (`Compliance Readiness`, `Risk Exceptions`, `Renewal Calendar`, `Executive Report` for `:admin` and `:editor`).
   - Extract a single shared `<.ownership_tabs>` component used consistently across `/ownership`, `/ownership/delivery`, and `/ownership/landscape`.
2. **Collapsible Onboarding Banners (`ravner-base-2s6`)**:
   - Replace static always-open onboarding cards on `/ownership`, `/ownership/delivery`, and `/ownership/projects/:id` with a lightweight `<details>` toggle (`How this works`) that stays collapsed by default once data exists, while keeping genuine gap warnings (e.g., `No team members yet`) prominent.
3. **Digital Landscape Governance Filters & Compact Table View (`ravner-base-54o`)**:
   - Replace the 10-button application type bar with a compact `<select>` filter, add 3 governance quick-filters (`Missing Owner`, `Agency Code`, `Undocumented`), add a clear button to the search input, and introduce a **Cards / Table** view switcher.
4. **ApplicationShow Scrollable Tabs, Overview Readiness Banner & Unified Edit CTA (`ravner-base-z1c`)**:
   - Make the 9-tab bar horizontally scrollable (`overflow-x-auto whitespace-nowrap`), compute/surface `Readiness Gaps` directly on `Overview` with a count badge on the `Topology Map` tab, and consolidate editing around the primary `Edit Application` CTA.
5. **Ownership Overview Live Search & Gap Filter (`ravner-base-3p5`)**:
   - Add instant search (by brand, organization, or project name) and an `Only with gaps` filter toggle on `/ownership`.
6. **Compliance Readiness Inline Control Drill-Down (`ravner-base-d5g`)**:
   - Extend `ComplianceEvaluator` controls with bounded `items` (up to 10 concrete offending assets with `label`, `detail`, `href`, and optional `accept_risk_href`) and add an expandable drill-down panel per control on `/admin/compliance`.

## Consequences
- Editors and admins share a single, predictable top-level entry point for all governance and compliance workflows.
- Returning operators immediately see actionable portfolio data above the fold instead of static onboarding prose.
- Auditors and engineering leads can go from a failing ISO 27001 / NIS2 / DORA control to the exact offending asset or Risk Exception form in 1 click.
