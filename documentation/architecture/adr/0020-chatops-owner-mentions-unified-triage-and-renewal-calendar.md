# 20. ChatOps Owner Mentions, Unified Triage & Renewal Calendar

Date: 2026-12-07

## Status
Accepted (Planned for `v0.30.0` — Beads: `ravner-base-ia2`, `ravner-base-d8y`, `ravner-base-7b2`)

## Context
Although `v0.27.0`–`v0.29.0` introduced `Person` ChatOps handles (`teams_handle`, `slack_handle`, `telegram_handle`), `technical_owner` / `backup_contact` on Applications and Repositories, and noise-free SSL triage (`/admin/certificates`), three immediate operational friction points remain:

1. **Unaddressed ChatOps alerts**: Alerts posted to Microsoft Teams, Slack, and Telegram channels do not tag the responsible `technical_owner`, `PM`, or `PO`, causing bystander effect in shared incident channels.
2. **Inconsistent legacy admin triage screens**: `/admin/domain-registrations` and `/admin/breach-findings` still sit outside `<Layouts.admin_shell>`, lack operational-only default filters, and do not provide inline domain deprecation/lifecycle controls.
3. **Fragmented expiration tracking**: Operators must check SSL certificates (`/admin/certificates`) and WHOIS domain registrations (`/admin/domain-registrations`) separately instead of viewing a single chronological **Renewal Calendar**.

## Decision

1. **Native ChatOps Owner `@mention` Resolution (`ravner-base-ia2`)**:
   - Extend `Ravner.Notifications.AudienceResolver` to collect deduplicated `teams_handles`, `slack_handles`, and `telegram_handles` from resolved functional owners (`PM`, `PO`, `technical_owner`, `backup_contact`).
   - Extend `WebhookDispatcher` (Slack Block Kit `<@HANDLE>` / Teams Adaptive Card `msteams.entities` mention payload or fallback label) and `TelegramDispatcher` (`@handle` HTML-escaped mention line) to tag responsible owners automatically when handles are present.
   - Keep formatting safe and opt-out tolerant: missing handles gracefully fall back to plain owner names/emails without breaking delivery.

2. **Unified Admin Triage UX on `/admin/domain-registrations` & `/admin/breach-findings` (`ravner-base-d8y`)**:
   - Wrap both LiveViews in `<Layouts.admin_shell>` and add navigation entries under *Operations & System*.
   - Default `/admin/domain-registrations` to operational domains (`Domain.operational_states()`), add search, expiry bucket filters (`All`, `Expired`, `<= 30d`, `<= 90d`, `Healthy`), opt-in *Include retired* toggle, and inline Ash-audited `Deprecate` / lifecycle change actions.
   - Add search, severity/status filters, and operational domain filtering to `/admin/breach-findings`.

3. **Unified Renewal Calendar (`/admin/renewals`, `ravner-base-7b2`)**:
   - Add `Ravner.Domains.Renewals` (pure-Ecto read aggregation) combining Primary SSL expirations (`Apex`, `www.*`, `:priority`) and operational WHOIS domain registrations (and later `RiskException` expirations in ADR 0021) into a single chronological feed sorted by `expires_at ASC`.
   - Expose `/admin/renewals` (`RavnerWeb.AdminLive.Renewals`, behind `:require_editor`, inside `<Layouts.admin_shell>`) with horizon filters (`Overdue`, `Next 30d`, `Next 60d`, `Next 90d`, `All`), type filters (`SSL`, `WHOIS Domain`), search, and CSV export.

## Consequences
- Channel alerts immediately assign visible accountability to the exact engineer or PM owning the asset.
- Every operational triage view in `/admin/*` follows one consistent shell, noise-free default scope, and inline lifecycle pattern.
- Operators gain a single source of truth for upcoming renewals across SSL and WHOIS domains.
