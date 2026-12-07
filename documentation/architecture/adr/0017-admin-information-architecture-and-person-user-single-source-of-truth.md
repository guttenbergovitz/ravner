# 17. Admin Information Architecture & Person/User Single Source of Truth

Date: 2026-12-07

## Status
Accepted (Implementation on `feature/admin-reorg-and-person-user-sync`)

## Context
Two major usability issues accumulated as Ravner grew organically through `v0.26.0`:

1. **Confusing `User` vs `Person` split in Admin**:
   - `User` (`users`) represents authentication & access control (`email`, `password`, `role`, `active`, `supervisor_id`), whereas `Person` (`people`) represents an organizational contact & asset owner (`first_name`, `last_name`, `email`, `phone`, `mobile`, `organization_id`, PM/PO/Manager assignments).
   - While keeping `Person` separate is essential so non-login contacts (agency PMs, executives, clients) can own assets and receive notifications, creating a `User` did not automatically create or link a `Person`. Admins routinely created a `project_manager` user who then saw 0 assets and did not appear in PM dropdowns.
   - `Person` lacked direct chat handle fields (`teams_handle`, `slack_handle`, `telegram_handle`) for modern ChatOps contact lookup.
2. **Fragmented Admin Navigation**:
   - The top navbar Admin dropdown listed 15 flat, unrelated links (`Breach Findings`, `SSL Certificates`, `Users`, `People`, `Invites`, `Jobs`, `Telemetry`, `API Tokens`, `Settings`), while core configuration pages (`Delivery Channels`, `Notification Routing`, `System Status`, `Backup`) were buried at the bottom of `/admin/settings` or lacked consistent navigation.

## Decision

1. **`Person` as Single Source of Truth for Profile & Contacts + Automatic `User <-> Person` Sync**:
   - Extend `Ravner.Inventory.Person` with optional ChatOps contact attributes: `teams_handle`, `slack_handle`, and `telegram_handle` (audited via `AshPaperTrail` + `VersionActor`).
   - Introduce `Ravner.Accounts.DirectorySync`:
     - `ensure_person_for_user(user, opts)` — links an existing unlinked `Person` matching `user.email` (case-insensitive) or creates a new `Person` from the user's name and email.
     - `auto_link_matching_people(opts)` — idempotently links all unlinked `Person` rows whose email matches an existing `User`.
     - `user_scope_preview(user)` — returns a concise summary (`global?: boolean`, `projects_count`, `domains_count`, `linked_person`) so admins can immediately see what a scoped user can access.
   - Wire `ensure_person_for_user/2` into admin user creation and invite acceptance (enabled by default).

2. **Unified Admin Shell (`<Layouts.admin_shell>`) with 4-Section Left Sidebar**:
   - Wrap `/admin/*` configuration and directory LiveViews in a dedicated `<Layouts.admin_shell>` component featuring a crisp, line-art Heroicons left sidebar organized into four clear groups:
     1. **People & Access**: Users & Logins (`/admin/users`), People Directory (`/admin/people`), Invites (`/admin/invites`), API Tokens (`/admin/api-tokens`), OpenAPI Docs (`/api/swagger-ui`).
     2. **Notifications & Delivery**: Delivery Channels (`/admin/settings/delivery`), Routing Rules & Logs (`/admin/settings/notifications`), Legacy Uptime Policies (`/admin/uptime/notifications`).
     3. **Integrations & API Keys**: Integrations & Scanner Keys (`/admin/settings`).
     4. **Operations & System**: Asset Triage (`/admin/triage`), Background Jobs (`/admin/jobs`), Telemetry & OTel (`/admin/telemetry`), System Status (`/admin/settings/system`), Backup & Restore (`/admin/settings/backup`).
   - Simplify the top navbar Admin dropdown to concise category entry points instead of a 15-item flat list.

3. **Actionable Directory UX on `/admin/users` and `/admin/people`**:
   - `/admin/users`: display an **Ownership Profile & Scope** column (`Global` vs `Linked · N projects, M domains` vs warning `No linked profile — sees 0 assets` + 1-click **Create / Link Profile**) and a header **Auto-link by Email** button.
   - `/admin/people`: display a **Login Account** column (`Active (Role)` vs `Contact only` + 1-click **Invite to Ravner** pre-filling email), plus `teams_handle`, `slack_handle`, and `telegram_handle` inputs in the Person modal.

## Consequences

### Positive
- Admins immediately understand and navigate all settings (Email/ChatOps delivery, Notification Routing, Integrations, Users, People, Triage, Jobs, Backup) from one consistent sidebar.
- Creating a PM/PO user immediately makes them assignable as an owner and surfaces their live access scope.
- Non-login contacts remain first-class citizens in `People Directory` with 1-click upgrade to a Ravner login via Invite.

### Trade-offs & Guardrails
- All `Person` mutations continue to pass through Ash with `:actor` attribution (`AshPaperTrail` + `VersionActor`).
- Strict line-art iconography policy (`<.icon name="hero-..." />`, zero Unicode emoji).
- All changes must pass `mix precommit`.
