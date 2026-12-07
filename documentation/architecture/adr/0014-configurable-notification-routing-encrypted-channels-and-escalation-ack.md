# 14. Configurable Notification Routing, Encrypted Multi-Channel Delivery & Escalation Acknowledge

Date: 2026-12-07

## Status
Accepted (Implementation on `feature/configurable-notifications`)

## Context
At `v0.23.0`, Ravner has solid foundational building blocks for outbound alerts (`Ravner.DeliverySettings` with AEAD AES-256-GCM encryption for Email/SMS, `Ravner.Notifications.WebhookDispatcher` with Slack/Teams/Discord formatters and SSRF protection, `Domains.domain_escalation_chain/1` distinguishing functional and business owners), but four gaps limit operational usability:

1. **Fragmented channel configuration**:
   - `/admin/settings/delivery` configures only Email and SMS. Slack, Teams, and Discord webhook URLs are stored unencrypted in uptime recipient rows rather than centralized encrypted channel configuration.
   - **Telegram** (`Bot Token` + `chat_id`) is not yet supported.
2. **No role-based routing to business & functional owners**:
   - Operators must manually duplicate email addresses into notification groups instead of targeting dynamic ownership roles (`functional_owners`: PM/PO; `business_owners`: Organization/Brand Managers; `security_admins`).
3. **No unified rule matrix with healthy defaults**:
   - Uptime notifications (`Ravner.Uptime.Notifications`) and security/SSL notifications (`Ravner.Notifications`) operate as separate pipelines with no centralized admin UI for toggling event rules, channels, cooldowns, or business escalation delays.
4. **No lightweight incident acknowledge for escalation control**:
   - When an uptime outage occurs, functional owners have no way to acknowledge ownership of the incident to pause automatic escalation to business owners.

## Decision

We will unify Ravner's notification architecture into four layers respecting the Stop Line (Ash + `VersionActor` for governance configuration/rules; Ecto + Oban for high-throughput dispatch and delivery logs):

1. **Centralized Encrypted Channels (`DeliverySettings` + `NotificationChannel`)**:
   - Extend `Ravner.DeliverySettings` (AES-256-GCM, masked write-only secrets in UI) with global defaults for **Slack** (webhook URL), **Microsoft Teams** (webhook URL), **Discord** (webhook URL), and **Telegram** (bot token + default `chat_id`), alongside existing **Email** and **SMS**, each with a **Send Test** action.
   - Add a **Telegram dispatcher** (`https://api.telegram.org/bot<token>/sendMessage` via `Req`) alongside existing Slack/Teams/Discord dispatchers in `WebhookDispatcher`.
   - Support optional scoped channels (`Ravner.Notifications.Channel` Ash resource with AES-256-GCM `encrypted_config`, scoped optionally to a `Brand` or `Project`) for brand/team-specific ChatOps rooms.

2. **Dynamic Ownership Audience Resolver**:
   - Resolve notification recipients dynamically from the affected domain/application/project ownership graph (`Domains.domain_escalation_chain/1`):
     - `:functional_owners` → Domain/Project PM & PO emails.
     - `:business_owners` → Organization Manager & Brand Manager emails.
     - `:security_admins` → Active `:admin` user emails.
     - `:chatops` → Enabled global and project/brand-scoped Slack, Teams, Discord, and Telegram channels.

3. **Configurable Rule Matrix with Healthy Defaults (`NotificationRule`)**:
   - Add an Ash governance resource `Ravner.Notifications.Rule` (with `Ash.Policy.Authorizer` and `AshPaperTrail` + `VersionActor` audit trail) storing per-event routing: `event_type`, `enabled`, `notify_functional_owners`, `notify_business_owners`, `notify_security_admins`, `channels` (`email`, `slack`, `teams`, `discord`, `telegram`), `cooldown_minutes`, and `business_escalation_minutes`.
   - Seed healthy, low-noise defaults automatically (and expose **Reset to Recommended Defaults** in Admin UI):
     - `uptime_down`: Functional owners (Email immediately), Business owners (Email escalated after 30 min if unacknowledged), ChatOps immediately, 15 min cooldown.
     - `uptime_recovered`: Functional owners + ChatOps immediately; Business owners only if previously escalated.
     - `secret_leak`: Functional + Business owners + ChatOps immediately, 60 min cooldown.
     - `critical_cve`: Functional + Business owners + ChatOps immediately, 24 h cooldown.
     - `high_cve`: Functional owners + ChatOps, Business owners off by default, 24 h cooldown.
     - `ssl_expiry_urgent` (<7d / expired): Functional + Business owners + ChatOps immediately, 24 h cooldown.
     - `ssl_expiry_warning` (<14d): Functional owners + ChatOps, 72 h cooldown.
     - `breach_finding`: Functional + Business owners + ChatOps immediately, 24 h cooldown.
   - Record all dispatch attempts in a unified Ecto `notification_delivery_logs` table with status, channel, recipient summary, and error message, visible in the Admin UI.

4. **Lightweight Escalation Acknowledge (`downtime_windows`)**:
   - Add `acknowledged_by_id` and `acknowledged_at` to `downtime_windows`.
   - Clicking **Acknowledge** on an active downtime incident records the acting user and suppresses automatic business-owner escalation for that downtime window while showing who owns remediation.

## Consequences

### Positive
- One encrypted Admin configuration screen for Email, Slack, Teams, Discord, Telegram, and SMS — secrets never leak back to the browser.
- Functional (PM/PO) and business (Org/Brand) owners automatically receive the right alerts without manual email list maintenance, with sensible anti-spam defaults.
- Auditability of who enabled/disabled critical notification rules via `VersionActor`.
- Lightweight `Acknowledge` prevents unnecessary executive/business escalations when operators are already investigating an outage.

### Trade-offs & Guardrails
- Secrets in `DeliverySettings` and `NotificationChannel` must always be encrypted with AEAD AES-256-GCM before persistence and never rendered in plaintext in LiveView assigns or HTML.
- All outbound HTTP calls (Slack, Teams, Discord, Telegram) must use `:req` inside Oban workers with SSRF validation (`WebhookDispatcher.validate_url/2`) and bounded timeouts.
- All changes must pass full `mix precommit`.
