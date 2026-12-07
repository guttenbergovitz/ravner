# 16. Asset Triage Workbench, Bulk Ownership Classification & Line-Art Iconography

Date: 2026-12-07

## Status
Accepted (Implementation on `feature/asset-triage-and-bulk-classification`)

## Context
As Ravner's inventory grows across domains, projects, applications, and repositories, manual one-by-one classification creates significant operational friction:
1. **Domains** (`/domains`) already support bulk assignment to Brand, Organization, and Project, plus lifecycle transitions, but lack a dedicated orphan/triage view and bulk attachment to an `Application`.
2. **Projects** have no bulk assignment for `project_manager_id`, `product_owner_id`, or `organization_id`.
3. **Applications** have no bulk classification for `project_id`, `criticality`, `code_custody`, or `documentation_status`.
4. **Repositories** have no bulk assignment for `project_id` or `application_id` linking.
5. **Iconography consistency**: A few legacy templates and Mermaid labels still contain Unicode emoji characters instead of Ravner's Synergy minimalist line-art iconography (`<.icon name="hero-..." />`).

## Decision

1. **Governance-Audited Bulk Classification Facade (`Ravner.Inventory.BulkClassification` + `Ravner.Domains`)**:
   - Route every bulk write through existing Ash resources with explicit `:actor` propagation so `Ash.Policy.Authorizer` and `AshPaperTrail` + `VersionActor` remain enforced on every modified record:
     - `Inventory.bulk_assign_projects(ids, attrs, opts)` — bulk update `project_manager_id`, `product_owner_id`, `organization_id`.
     - `Inventory.bulk_classify_applications(ids, attrs, opts)` — bulk update `project_id`, `criticality`, `code_custody`, `documentation_status`.
     - `Inventory.bulk_assign_repositories(ids, attrs, opts)` — bulk assign `project_id` and optionally link to `application_id` via `link_application_repository/3`.
     - `Domains.bulk_attach_application(domain_ids, application_id, opts)` — bulk mount domains onto an `Application` via `link_application_domain/3`.
     - `Inventory.triage_summary()` — fast aggregate counts of unclassified / orphan assets across all 4 asset classes.

2. **Unified Asset Triage & Bulk Classification Workbench (`/admin/triage`)**:
   - Add `RavnerWeb.AdminLive.AssetTriage` behind `:require_authenticated_user` and `:require_admin` (or `:require_editor`, matching write policies on Inventory/Domains).
   - Provide 4 focused tabs with live orphan counts:
     - **Domains** (unassigned to project or application) — bulk assign Brand, Organization, Project, Application, or Lifecycle.
     - **Projects** (missing PM, PO, or Organization) — bulk assign PM, PO, Organization.
     - **Applications** (missing project, undocumented, or default criticality) — bulk assign Project, Criticality, Code Custody, Documentation Status.
     - **Repositories** (unlinked to project or application) — bulk assign Project and link Application.
   - Include wildcard/substring search filtering (e.g. `*.brand.pl`, `acme/shop`), a toggle between *Unclassified Only* and *All*, and **Select All Filtered** for one-pass classification.

3. **Strict Line-Art Iconography Policy (Zero Emoji in UI)**:
   - Replace any remaining Unicode emoji in LiveView templates and Mermaid serializers with clean line-art Heroicons (`<.icon name="hero-..." />`) or plain technical labels.

## Consequences

### Positive
- Classifying dozens or hundreds of domains, projects, applications, and repositories takes seconds instead of repetitive per-record clicks.
- Every bulk change preserves full RBAC enforcement and per-record `VersionActor` audit trails.
- Consistent, clean Synergy aesthetic using crisp line-art icons with zero emoji clutter.

### Trade-offs & Guardrails
- Bulk operations run sequentially through Ash actions per record to preserve policy checks and audit versions; UI caps selection feedback clearly and reports updated counts.
- All changes must pass `mix precommit`.
