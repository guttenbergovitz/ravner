# Admin Panel Architecture & People/Users Directory

This document describes Ravner's reorganized Admin Shell and unified `User <-> Person` mental model introduced in [ADR 0017](adr/0017-admin-information-architecture-and-person-user-single-source-of-truth.md).

## Mental Model: `Person` vs `User`

- **`Person` (`/admin/people`)**: Single source of truth for personal profile and contact data (`first_name`, `last_name`, `title`, `email`, `phone`, `mobile`, `teams_handle`, `slack_handle`, `telegram_handle`, `organization_id`). Assigned as PM, PO, Organization Manager, or Brand Manager. Can exist without a login account (`Contact only`) to receive alerts and appear on topology maps.
- **`User` (`/admin/users`)**: Authentication and RBAC role (`admin`, `editor`, `viewer`, `project_manager`, `product_owner`, `pm_supervisor`, `delivery_head`, `organization_manager`, `brand_manager`). Linked 1:1 to `Person` via `people.user_id`.

## Admin Sidebar Groups (`<Layouts.admin_shell>`)

1. **People & Access**: Users & Logins, People Directory, Invites, API Tokens, REST API (OpenAPI).
2. **Notifications & Delivery**: Delivery Channels (Email/SMS/Slack/Teams/Discord/Telegram), Routing Rules & Logs, Uptime Policies.
3. **Integrations & API Keys**: External scanner and VCS provider keys (`/admin/settings`).
4. **Operations & System**: Asset Triage (`/admin/triage`), Background Jobs, Telemetry & OTel, System Status, Backup & Restore.

## Phased Rollout Plan

1. **Admin 1**: Add `teams_handle`, `slack_handle`, `telegram_handle` to `Person` + implement `Ravner.Accounts.DirectorySync` (`ensure_person_for_user/2`, `auto_link_matching_people/1`, `user_scope_preview/1`) + auto-sync on user creation and invite acceptance.
2. **Admin 2**: Build `<Layouts.admin_shell>` 4-group sidebar component, wrap Admin LiveViews, and streamline the top navbar Admin dropdown.
3. **Admin 3**: Upgrade `/admin/users` (Ownership Profile & Scope Preview, 1-click *Create / Link Profile*, *Auto-link by Email*) and `/admin/people` (Login Status, 1-click *Invite to Ravner*, Teams/Slack/Telegram fields).
