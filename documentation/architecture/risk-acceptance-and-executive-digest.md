# Risk Acceptance, Historical Trends & Executive Digest (Spec — ADR 0021)

Target release: **`v0.31.0`**

## 1. Risk Acceptance Resource (`Ravner.Governance.RiskException`, `ravner-base-8rx`)

### Ash Resource & Migration
Table: `risk_exceptions` (+ `risk_exceptions_versions` via `AshPaperTrail` + `VersionActor`).
- `id` (integer PK)
- `target_type` (`:string`, required: `"domain" | "application" | "repository"`)
- `target_id` (`:integer`, required)
- `finding_ref` (`:string`, required — e.g. `"CVE-2026-1234"`, `"missing_technical_owner"`, `"ssl_legacy"`)
- `title` (`:string`, required)
- `justification` (`:string`, required)
- `status` (`:string`, default `"active"`: `"active" | "expired" | "revoked"`)
- `expires_at` (`:utc_datetime`, required, must be in the future and `<= 365` days on create/renew)
- `approved_by_id` (`references(:users, on_delete: :nilify_all)`)
- `owner_person_id` (`references(:people, on_delete: :nilify_all)`)
- `revoked_at` (`:utc_datetime`), `revocation_reason` (`:string`)

### Policies & Actions
- Read: all authenticated users.
- Create / Revoke / Renew: `:admin` and `:editor` (`Ash.Policy.Authorizer`).
- Automatic expiry sweep: marks `active` exceptions past `expires_at` as `expired` and integrates into `/admin/renewals` (`kind: :risk_exception`).

### UI
- `/admin/risk-exceptions` (`RavnerWeb.AdminLive.RiskExceptions`, behind `:require_editor`, inside `<Layouts.admin_shell>`): create, filter (`Active`, `Expiring <= 30d`, `Expired`, `Revoked`), renew, and revoke risk exceptions.

---

## 2. Historical Portfolio Risk Snapshots (`ravner-base-i0x`)

### Pure-Ecto Schema (`Ravner.Governance.PortfolioRiskSnapshot`)
Table: `portfolio_risk_snapshots` (unique index on `snapshot_date`).
- `snapshot_date` (`:date`, required, unique)
- `total_domains` (`:integer`)
- `primary_ssl_expired` (`:integer`)
- `primary_ssl_soon_14d` (`:integer`)
- `critical_findings` (`:integer`)
- `high_findings` (`:integer`)
- `active_secrets` (`:integer`)
- `unclassified_assets` (`:integer`)
- `critical_apps_missing_owner` (`:integer`)
- `active_outages` (`:integer`)
- `composite_risk_score` (`:integer`, 0–100)

### Oban Worker & Dashboard Chart
- `Ravner.Workers.PortfolioRiskSnapshotWorker`: idempotent daily upsert (`on_conflict: :replace_all`, `conflict_target: :snapshot_date`), scheduled daily via Oban Cron (`0 3 * * *`).
- `/dashboard`: lightweight inline SVG **Risk & Hygiene Trend** (last 30d / 90d) showing `composite_risk_score` plus week-over-week delta badges.

---

## 3. Weekly Executive Digest & Printable Report (`ravner-base-0e4`)

### Scheduled Digest (`Ravner.Workers.WeeklyExecutiveDigestWorker`)
- Runs weekly via Oban Cron (e.g. Mondays 07:30 UTC), guarded by a `DeliverySettings` flag `weekly_digest_enabled`.
- Computes current snapshot vs 7-day-ago snapshot deltas and dispatches a crisp HTML/plain email to active `:admin` and Business Owner recipients (and optional summary to enabled ChatOps channels).

### Printable Executive Readiness Report (`/admin/reports/executive`)
- LiveView behind `:require_editor`, clean print stylesheet (`@media print` hides sidebar/nav) + **Export Markdown** & **Print / Save PDF** buttons.
- Covers: Executive KPIs & 7d deltas, Critical Applications Readiness table, Top Expiring Renewals (30d), Active Risk Exceptions, and Unclassified Assets summary.
