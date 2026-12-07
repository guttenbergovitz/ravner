# 22. Enterprise OIDC SSO, Issue Tracker Sync & Continuous Drift Detection

Date: 2026-12-07

## Status
Accepted (Planned for `v0.32.0` — Beads: `ravner-base-7nl`, `ravner-base-wfq`, `ravner-base-p9h`)

## Context
For enterprise B2B adoption and day-to-day engineering workflow integration, three capabilities are decisive:

1. **Identity & Access Management (SSO)**: Organizations using Microsoft Entra ID (Azure AD), Google Workspace, or Okta require Single Sign-On so employee offboarding immediately revokes Ravner access without managing local passwords.
2. **Engineering Remediation Handoff (Jira / GitHub Issues)**: Engineers live in Jira and GitHub Issues, not governance portals. Creating a pre-populated remediation ticket in one click—assigned to the asset's `technical_owner`—bridges governance detection and engineering execution.
3. **Continuous Drift Detection (Shadow IT & Production Changes)**: Point-in-time scans miss unexpected production changes such as sudden IP/DNS shifts, hosting provider migrations, or newly appearing subdomains.

## Decision

1. **Enterprise OIDC Single Sign-On (`ravner-base-7nl`)**:
   - Store encrypted OIDC provider configurations (Issuer URL, Client ID, AES-256-GCM encrypted Client Secret, allowed email domains, default role, optional group-to-role mapping) via `Ravner.DeliverySettings` and expose configuration in `/admin/settings/sso` (`<Layouts.admin_shell>` under *Integrations & Keys*).
   - Implement `Ravner.Accounts.OidcClient` using `:req` (standard OIDC Discovery `.well-known/openid-configuration`, authorization code flow with `state` + `nonce` + PKCE `S256`, ID token verification).
   - Add `/auth/oidc/:provider` and `/auth/oidc/:provider/callback` controller routes; on successful authentication, look up or provision the `User`, invoke `Accounts.ensure_person_for_user/2` (`DirectorySync`), and log the user in via standard `UserAuth.log_in_user/3`.

2. **Issue Tracker Integration — Jira & GitHub Issues (`ravner-base-wfq`)**:
   - Store encrypted Jira (Base URL, Email/Username, API Token, Default Project Key, Issue Type) and GitHub Issues (Repo `owner/name` fallback + PAT/Token) credentials in `DeliverySettings` (`/admin/settings` or `/admin/settings/integrations`).
   - Implement `Ravner.Integrations.IssueTracker` using `:req` and record created ticket links (`external_tickets` pure-Ecto table: `target_type`, `target_id`, `finding_ref`, `provider`, `external_key`, `external_url`, `created_by_id`) to prevent duplicate ticket creation.
   - Add 1-click **"Create Ticket"** buttons on Security Findings, Repository CVEs/Secrets, and Application Readiness Gaps.

3. **Continuous Drift Detection (`ravner-base-p9h`)**:
   - Add a **pure-Ecto** `domain_drift_events` table (`domain_id`, `drift_type`: `ip_changed` | `hosting_changed` | `new_subdomain` | `headers_degraded`, `previous_value`, `new_value`, `severity`, `acknowledged_at`, `acknowledged_by_id`) on the runtime side of the Stop Line.
   - Detect drift inside existing scan ingestion pipelines (`DomainMetadata` upsert / subdomain discovery) and emit structured notifications through `Ravner.Notifications.Router` with owner `@mention` (ADR 0020).
   - Surface recent unacknowledged drift events on `/dashboard` and `/domains/:id`.

## Consequences
- Eliminates the #1 enterprise security review blocker (local-only passwords) while preserving local admin break-glass login.
- Turns Ravner findings directly into tracked engineering work in Jira or GitHub without copy-pasting.
- Provides proactive Shadow IT and infrastructure change detection using existing scanner telemetry with zero extra external containers.
