# Governance & Ownership UX Overhaul and Compliance Drill-Down

This document specifies the `v0.34.0` UX/UI improvements across Ravner's **Governance** and **Ownership** interfaces (see [ADR 0024](adr/0024-governance-and-ownership-ux-overhaul.md)).

## 1. Unified Governance Navigation & Shared Ownership Tabs (`ravner-base-cls`)
- **Top Navbar (`RavnerWeb.Layouts`)**:
  - `Governance` dropdown splits into two labeled sections:
    - *Ownership & Architecture*: Digital Landscape (BDAT), Brands & Organizations, Delivery & PM Hierarchy.
    - *Compliance & Risk* (visible to `:admin` and `:editor`): Compliance Readiness, Risk Exceptions, Renewal Calendar, Executive Report.
- **Shared Ownership Sub-Navigation (`RavnerWeb.Components.OwnershipNav`)**:
  - Single reusable `<.ownership_tabs active={...} current_scope={@current_scope} />` rendered identically on `/ownership`, `/ownership/delivery`, and `/ownership/landscape`.

## 2. Collapsible Onboarding Banners (`ravner-base-2s6`)
- Static explanation boxes on `/ownership`, `/ownership/delivery`, and `/ownership/projects/:id` are wrapped in native HTML `<details>` elements (closed by default when records exist, open when empty) so operational tables sit immediately above the fold.
- Actionable gap callouts (e.g. `No team members yet`) remain always visible outside `<details>`.

## 3. Digital Landscape Governance Filters & Compact Table (`ravner-base-54o`)
- Compact filter bar on `/ownership/landscape` (`Catalog` tab):
  - Search input with clear (`X`) button.
  - Governance quick-toggles: `Critical Only`, `Missing Owner`, `Agency Code`, `Undocumented`.
  - Application type `<select>` dropdown instead of 10 wrapping buttons.
  - View mode switcher (`Cards` / `Table`) — Compact Table displays Name, Type, Criticality, Technical Owner, Code Custody, Docs Status, and Linked Domains/Repos.

## 4. ApplicationShow UX Polish (`ravner-base-z1c`)
- Scrollable tab strip (`overflow-x-auto whitespace-nowrap`) preventing layout wrapping on 1280px–1440px screens.
- Lightweight readiness gap summary computed on mount so:
  - `Overview` displays a compact **Readiness Attention** strip when gaps exist (linking directly to `Topology & Gaps` or `Edit Application`).
  - The `Topology Map` tab displays a gap count badge when `gaps_count > 0`.
- Single primary `Edit Application` CTA in the header (`Quick Edit` removed from header clutter).

## 5. Ownership Overview Search & Gap Filter (`ravner-base-3p5`)
- `/ownership` gains a live filter bar:
  - Search by Brand, Organization, or Project name (`#ownership-search-input`).
  - `Only with gaps` toggle (`#ownership-gaps-toggle`) filtering to brands/orgs containing projects without team members or without applications.

## 6. Compliance Readiness Inline Drill-Down (`ravner-base-d5g`)
- `Ravner.Governance.ComplianceEvaluator` attaches an `items` list (capped at 10 per control for fast rendering) to controls with concrete offending records (unclassified assets, critical apps missing owner, expiring/expired primary SSL, repos with secrets, down monitors, critical/agency apps missing docs, unacknowledged drift events, overdue risk exceptions).
- On `/admin/compliance`, controls with `items != []` expose a `Details (N)` toggle button expanding an inline list with direct `Open` and `Accept Risk` links.
