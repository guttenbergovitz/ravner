# Asset Triage & Bulk Ownership Classification

This document describes Ravner's **Asset Triage Workbench** (`/admin/triage`) and bulk classification APIs introduced in [ADR 0016](adr/0016-asset-triage-workbench-and-bulk-ownership-classification.md).

## Problem Solved

When onboarding a new brand, importing domains, or syncing repositories from Bitbucket/GitHub, dozens of assets arrive without an assigned Project, PM/PO, Application, or Criticality tier. Editing each record individually does not scale.

## Workbench Capabilities (`/admin/triage`)

1. **Live Orphan Counters**: Displays counts of unclassified Domains, Projects missing PM/PO, Applications missing Project/Docs, and Repositories missing Project/Application.
2. **Pattern Filtering & Select All Filtered**: Filter by name/URL substring (e.g. `shop`, `.de`, `acme/`) and toggle between *Unclassified Only* and *All*.
3. **One-Pass Bulk Assignment**:
   - **Domains**: Assign Brand, Organization, Project, attach to an Application, or set Lifecycle.
   - **Projects**: Assign Project Manager (PM), Product Owner (PO), and Organization.
   - **Applications**: Assign Project, Criticality (`mission_critical`, `tier_1`, `operational`, `internal`), Code Custody (`internal`, `agency`, `vendor`, `unknown`), and Documentation Status.
   - **Repositories**: Assign Project and link to an Application (`primary`, `frontend`, `backend`, `infra`, `webcomponent`, `library`).

## Governance & Auditability

All bulk mutations delegate to Ash resources with the acting user (`:actor`), enforcing `Ash.Policy.Authorizer` and recording per-record audit entries via `AshPaperTrail` + `VersionActor`.

## Phased Rollout Plan

1. **Triage 1**: Backend bulk classification APIs (`Inventory.BulkClassification`, `Domains.bulk_attach_application/3`, `Inventory.triage_summary/0`) + unit tests.
2. **Triage 2**: `/admin/triage` LiveView Workbench (`RavnerWeb.AdminLive.AssetTriage`) with 4 tabs, search/unclassified toggle, Select All Filtered, and bulk action forms + LiveView tests.
3. **Triage 3**: Navigation entry points + full removal of Unicode emoji from UI templates and Mermaid serializer in favor of crisp line-art Heroicons (`<.icon>`).
