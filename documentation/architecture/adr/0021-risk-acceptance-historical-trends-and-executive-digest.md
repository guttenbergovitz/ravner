# 21. Risk Acceptance Governance, Historical Risk Trends & Weekly Executive Digest

Date: 2026-12-07

## Status
Accepted (Planned for `v0.31.0` — Beads: `ravner-base-8rx`, `ravner-base-i0x`, `ravner-base-0e4`)

## Context
To satisfy executive leadership (CTO, CISO, Brand Managers) and compliance frameworks (ISO 27001, NIS2, DORA), Ravner must move beyond point-in-time detection to auditable risk governance and trend reporting:

1. **No formal Risk Acceptance / Exception workflow**: Teams cannot formally accept a non-critical CVE, missing runbook, or legacy SSL exception with a documented justification, approver, and mandatory expiration date.
2. **No historical trend memory**: `/dashboard` shows only the current snapshot; leadership cannot answer whether security risk, orphan counts, or SSL hygiene are improving or degrading over 30–90 days.
3. **No automated Executive Digest or board-ready report**: Executives rarely log into operational dashboards daily; they require a concise, scoped weekly digest via Email/ChatOps and a printable readiness report.

## Decision

1. **Auditable Risk Acceptance Resource (`Ravner.Governance.RiskException`, `ravner-base-8rx`)**:
   - Model `RiskException` as an **Ash Resource** (`Ash.Policy.Authorizer` + `AshPaperTrail` + `VersionActor`) in `Ravner.Governance` (strictly on the Governance side of the Stop Line).
   - Fields: `target_type` (`domain`, `application`, `repository`), `target_id`, `finding_ref` (e.g. CVE ID, secret fingerprint, readiness gap code), `title`, `justification`, `status` (`active`, `expired`, `revoked`), `expires_at` (required, max 365 days), `approved_by_id` (`users`), `owner_person_id` (`people`).
   - Explicit actions: `:create`, `:revoke`, `:renew`, `:expire` (enforced by Ash policies: `:admin` and `:editor` may create/revoke; all authenticated users with scope access may read).
   - Surface expiring risk exceptions in `/admin/renewals` (ADR 0020) and in `Notifications.Router`.

2. **Daily Portfolio Risk Snapshots & Trend Chart (`ravner-base-i0x`)**:
   - Store daily time-series snapshots in a **pure-Ecto** table `portfolio_risk_snapshots` (high-volume analytical runtime side of the Stop Line — no Ash overhead) populated by an Oban Cron worker `Ravner.Workers.PortfolioRiskSnapshotWorker`.
   - Captured metrics per day (`snapshot_date`, unique): `total_domains`, `primary_ssl_expired`, `primary_ssl_soon_14d`, `critical_findings`, `high_findings`, `active_secrets`, `unclassified_assets`, `critical_apps_missing_owner`, `active_outages`, `composite_risk_score`.
   - Render a lightweight, zero-JS-bloat SVG **30 / 90-day Risk & Hygiene Trend** panel on `/dashboard`.

3. **Weekly Executive Digest & Printable Readiness Report (`ravner-base-0e4`)**:
   - Add `Ravner.Workers.WeeklyExecutiveDigestWorker` (Oban Cron, configurable enable/schedule via `DeliverySettings`) sending a concise HTML/text digest to Security Admins and Business Owners summarizing week-over-week deltas, active outages, SSL attention, critical threats, and top readiness gaps.
   - Add `/admin/reports/executive` (`RavnerWeb.AdminLive.ExecutiveReport`, behind `:require_editor`, print-optimized CSS `@media print` + Markdown/CSV export) for board decks and audit evidence.

## Consequences
- Every risk acceptance has an auditable approver, rationale, and automatic expiration date.
- Leadership gains measurable week-over-week proof of risk reduction and compliance readiness without manual spreadsheet assembly.
- Architectural Stop Line is preserved: Ash governs `RiskException`; pure Ecto/Oban handles time-series snapshots and scheduled digests.
