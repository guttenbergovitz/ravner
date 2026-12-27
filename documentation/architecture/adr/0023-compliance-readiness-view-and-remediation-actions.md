# 23. Evidence-Based Compliance Readiness View (ISO 27001 / NIS2 / DORA) & 1-Click Remediation Actions

Date: 2026-12-07

## Status
Accepted (Implemented in `v0.33.0`)

## Context
By `v0.32.0`, Ravner continuously collects verifiable technical and governance telemetry across asset inventory, technical ownership, Primary SSL/TLS hygiene, repository CVEs and secrets, uptime monitoring, notification routing, OIDC SSO, directory synchronization, risk exceptions, and infrastructure drift.

However, auditors, CISOs, and compliance officers still had to manually assemble evidence from multiple screens to answer framework-specific questions for **ISO 27001:2022**, **NIS2**, and **DORA**. In addition, closing the loop from Readiness Gaps on `ApplicationShow` to `RiskException` creation or Jira/GitHub ticketing required manual navigation, and the `Weekly Executive Digest` flag lacked a UI toggle.

## Decision

1. **Live Evidence-Based Compliance Evaluator (`Ravner.Governance.ComplianceEvaluator`, `ravner-base-ph4`)**:
   - Compute 12 live controls directly from Ravner's operational tables (zero manual self-attestation checkboxes), mapping each control to **ISO 27001:2022**, **NIS2**, and **DORA** clauses:
     1. Asset Classification & Inventory Coverage
     2. Critical Application Technical Ownership
     3. Primary SSL/TLS Certificate Hygiene
     4. Critical Security Vulnerability Remediation
     5. Repository Secret Leakage Prevention
     6. Uptime Availability & Active Outages
     7. Alert Routing & Escalation Readiness
     8. Critical & Agency Application Documentation
     9. Enterprise Single Sign-On (OIDC)
     10. Scoped RBAC Directory Synchronization
     11. Risk Acceptance & Exception Hygiene
     12. Infrastructure & Shadow-IT Drift Monitoring
   - Score each control as `:pass` (100%), `:partial` (50%), or `:fail` (0%) with a human-readable `evidence` summary and direct `remediate_href`.
   - Provide `to_markdown/1` for auditor-ready Evidence Pack export.

2. **Compliance Readiness Matrix UI (`/admin/compliance`, `ravner-base-3az`)**:
   - Expose `/admin/compliance` (`RavnerWeb.AdminLive.Compliance`) in `:admin_governance` (`:require_editor`) inside `<Layouts.admin_shell>` under *Operations & System*.
   - Provide framework tabs (`All Controls`, `ISO 27001:2022`, `NIS2`, `DORA`), status filters (`All`, `Failing`, `Partial`, `Passing`), overall readiness percentage bar, live evidence table with 1-click **Remediate ->** links, **Export Audit Pack (Markdown)**, and **Print / PDF**.

3. **1-Click Remediation Actions & Weekly Digest Toggle (`ravner-base-8py`)**:
   - Add `?target_type=&target_id=&finding_ref=&title=` query prefill to `/admin/risk-exceptions` so **Accept Risk** links pre-populate the approval form in one click.
   - Wire 1-click **Create Ticket** (when Jira or GitHub Issues is active) and **Accept Risk** actions onto `ApplicationShow` Readiness Gaps.
   - Add a **Weekly Executive Digest** enable/disable toggle to `/admin/settings/notifications` backed by `DeliverySettings.set("weekly_digest_enabled", ...)`.

## Consequences
- Every compliance percentage is strictly backed by live database evidence and reproducible on demand.
- Auditors receive a structured ISO 27001 / NIS2 / DORA evidence pack in one click.
- Operators can move directly from a compliance gap or application readiness gap to remediation (Jira/GitHub ticket or time-bounded Risk Exception).

## Amendment (2026-12-27): technical evidence, not readiness

The view sees external scans, repositories and the inventory. A readiness percentage over that
slice read as a compliance statement, so it was removed. The page is now "Technical evidence":
every check states what it does not show, and the areas not checked at all are listed. Manual
controls, incident registers and supplier assessment belong to a GRC tool and are out of scope.
