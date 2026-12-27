# Configurable Notifications, Encrypted Channels & Escalation Routing

This document describes Ravner's unified notification architecture: encrypted multi-channel delivery (Email, Slack, Microsoft Teams, Discord, Telegram, SMS), dynamic role-based routing to functional and business owners, healthy defaults, and lightweight escalation acknowledge.

See also: [ADR 0014: Configurable Notification Routing, Encrypted Multi-Channel Delivery & Escalation Acknowledge](adr/0014-configurable-notification-routing-encrypted-channels-and-escalation-ack.md).

---

## 0. What is connected

| Rule | Sends when |
|---|---|
| `secret_leak`, `critical_cve`, `high_cve` | a repository scan finds a new or returned problem |
| `domain_finding` | a surface scan finds a new or returned critical or high problem |
| `ssl_expiry_urgent`, `ssl_expiry_warning` | a certificate check finds 14 days or less, repeated after the cooldown |
| `uptime_down`, `uptime_recovered` | an outage starts or ends |
| `breach_finding` | a breach lookup, which is started by hand, finds more leaked accounts than any earlier one |

All rules start switched off. The first recording of a domain or repository announces nothing. Project- and brand-scoped channels (`Ravner.Notifications.Channel`) described below are not implemented.

### Connecting a service

`/admin/settings/connections` lists every service and leads through connecting it. `Ravner.Integrations.Connections.Catalogue` describes what each one needs; add a service there and in the module that sends. The wizard tests values before they are saved and does not keep secrets in the page state. The older forms (delivery channels, ticketing) write the same settings.

A complete set saved in the interface comes before the server configuration (`SMTP_*`, `UPTIME_SMS_ADAPTER`, `TWILIO_*`, `AWS_*`).

## 1. Architecture Overview (Stop Line Split)

- **Governance Layer (Ash + `VersionActor`)**:
  - `Ravner.Notifications.Rule` — per-event routing rules (audiences, channels, cooldowns, escalation delay), protected by `:admin` policies and audited with `VersionActor`.
  - `Ravner.Notifications.Channel` — optional project/brand-scoped ChatOps channels with AES-256-GCM encrypted credentials.
- **Encrypted Global Config (`Ravner.DeliverySettings`)**:
  - AEAD AES-256-GCM encrypted storage for Email (SMTP/SES/Resend/Postmark), SMS (Twilio/SNS), Slack, Microsoft Teams, Discord, and Telegram (`bot_token` + `chat_id`). Secrets are write-only in the UI.
- **Runtime Dispatch Layer (Pure Ecto + Oban)**:
  - `Ravner.Notifications.Router` — evaluates rules, enforces cooldowns, resolves dynamic owner emails via `Domains.domain_escalation_chain/1`, and enqueues Oban delivery jobs.
  - `Ravner.Notifications.TelegramDispatcher` & `WebhookDispatcher` — outbound HTTP via `:req` with SSRF checks and timeouts.
  - `notification_delivery_logs` — append-only Ecto delivery audit log surfaced in Admin UI.

---

## 2. Dynamic Audience Resolution

| Audience Flag | Resolved From | Typical Recipients |
|---|---|---|
| **Functional Owners** | Domain/Project PM & PO (`escalation_chain` Level 1) | Operational leads responsible for fixing outages/CVEs |
| **Business Owners** | Organization Manager & Brand Manager (`escalation_chain` Levels 2–3) | Business stakeholders notified on critical risks or unacknowledged outages |
| **Security Admins** | Active `:admin` users | Platform & security governance team |
| **ChatOps Channels** | Global encrypted defaults + Brand/Project-scoped channels | Slack, Microsoft Teams, Discord, Telegram rooms |

---

## 3. Recommended Default Matrix

| Event | Functional Owners | Business Owners | ChatOps (Slack/Teams/Discord/TG) | Cooldown |
|---|---|---|---|---|
| `uptime_down` | Email (immediate) | Email (escalated after 30 min unless acknowledged) | Immediate | 15 min |
| `uptime_recovered` | Email | Only if escalated | Immediate | — |
| `secret_leak` | Email (immediate) | Email (immediate) | Immediate | 60 min |
| `critical_cve` | Email (immediate) | Email | Immediate | 24 h |
| `high_cve` | Email | Off by default | Yes | 24 h |
| `ssl_expiry_urgent` (<7d / expired) | Email | Email | Immediate | 24 h |
| `ssl_expiry_warning` (<14d) | Email | Off by default | Yes | 72 h |
| `breach_finding` | Email | Email | Immediate | 24 h |

---

## 4. Escalation & Lightweight Acknowledge

- Active `downtime_windows` support `acknowledged_by_id` and `acknowledged_at`.
- Clicking **Acknowledge** on an active outage suppresses business-owner escalation for that window and displays who owns remediation in the Uptime UI.
- Policies under Uptime, Notifications add recipients. An address that a rule has just reached does not get the same message from a policy.
- A site that goes down again within the cooldown is not announced at once. `Ravner.Notifications.OutageAlerts` looks again when the cooldown has passed; an outage that is still open and not acknowledged is then announced and escalated. If nobody was told about an outage, nobody is told about its end.
- Business owners get the end of an outage only if they got the escalation.
