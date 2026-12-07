# Enterprise OIDC SSO, Issue Tracker Sync & Continuous Drift Detection (Spec — ADR 0022)

Target release: **`v0.32.0`**

## 1. Enterprise OIDC Single Sign-On (`ravner-base-7nl`)

### Configuration (`/admin/settings/sso`)
- Stored encrypted (AES-256-GCM) via `Ravner.DeliverySettings`:
  - `oidc_enabled` (`"true" | "false"`)
  - `oidc_provider_label` (e.g. `"Microsoft Entra ID"`, `"Google Workspace"`, `"Okta"`)
  - `oidc_issuer_url` (e.g. `https://login.microsoftonline.com/<tenant>/v2.0`)
  - `oidc_client_id`
  - `oidc_client_secret` (write-only encrypted)
  - `oidc_allowed_domains` (comma-separated allowlist, e.g. `"company.com"`)
  - `oidc_default_role` (default `"viewer"`)

### Auth Flow (`Ravner.Accounts.OidcClient` + `OidcAuthController`)
- Pure `:req` implementation (no heavy OAuth frameworks):
  1. `GET /auth/oidc/login`: fetches discovery doc (`/.well-known/openid-configuration`), generates `state`, `nonce`, and PKCE `code_verifier`/`code_challenge` (`S256`), stores in signed session, redirects to `authorization_endpoint`.
  2. `GET /auth/oidc/callback`: verifies `state`, exchanges code at `token_endpoint`, verifies ID token claims (`iss`, `aud`, `exp`, `nonce`) and email domain allowlist.
  3. Finds existing `User` by email (rejects inactive users!) or auto-provisions with `oidc_default_role`, calls `Accounts.ensure_person_for_user/2` (`DirectorySync`), and signs in via `UserAuth.log_in_user/3`.
- Login page (`/users/log-in`) displays **"Sign in with <Provider Label>"** when `oidc_enabled == true`, keeping local email/password login available as break-glass.

---

## 2. Issue Tracker Integration — Jira & GitHub Issues (`ravner-base-wfq`)

### Configuration & Persistence
- Encrypted credentials in `DeliverySettings` (`/admin/settings`):
  - **Jira**: `jira_base_url`, `jira_email`, `jira_api_token` (encrypted), `jira_project_key`, `jira_issue_type` (`"Task"` / `"Bug"`).
  - **GitHub Issues**: `github_issues_token` (encrypted), `github_issues_default_repo` (`"org/repo"`).
- Pure-Ecto `external_tickets` table:
  - `target_type`, `target_id`, `finding_ref`, `provider` (`"jira" | "github"`), `external_key` (e.g. `"SEC-142"` or `"org/repo#88"`), `external_url`, `created_by_id`, timestamps.

### Service & UI
- `Ravner.Integrations.IssueTracker.create_ticket/2` using `:req`.
- 1-click **"Create Ticket"** action on Security Findings, Repository CVEs/Secrets, and Application Readiness Gaps; once created, renders a clickable external badge (`SEC-142` / `#88`) instead of allowing duplicates.

---

## 3. Continuous Drift Detection (`ravner-base-p9h`)

### Pure-Ecto Schema (`Ravner.Domains.DriftEvent`)
Table: `domain_drift_events`:
- `domain_id` (`references(:domains, on_delete: :delete_all)`)
- `drift_type` (`"ip_changed" | "hosting_changed" | "new_subdomain" | "headers_degraded"`)
- `severity` (`"info" | "warning" | "high"`)
- `previous_value` (`:string`)
- `new_value` (`:string`)
- `acknowledged_at` (`:utc_datetime`)
- `acknowledged_by_id` (`references(:users, on_delete: :nilify_all)`)

### Detection & Alerting
- Hooked into `Domains.upsert_domain_metadata/2` (comparing previous `ip_v4` / `hosting_platform` on operational Primary domains) and subdomain discovery (flagging newly discovered subdomains on monitored apex domains).
- Emits drift notifications via `Ravner.Notifications.Router` (inheriting cooldowns, owner resolution, and ADR 0020 `@mention`s).
- Surfaces unacknowledged drift events on `/dashboard` and `/domains/:id` with 1-click **Acknowledge**.
