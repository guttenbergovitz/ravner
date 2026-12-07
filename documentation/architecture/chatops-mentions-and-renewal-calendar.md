# ChatOps Owner Mentions, Unified Triage & Renewal Calendar (Spec — ADR 0020)

Target release: **`v0.30.0`**

## 1. ChatOps Owner `@mention` Resolution (`ravner-base-ia2`)

### Data Contract (`Ravner.Notifications.AudienceResolver`)
Extend `resolved_audience()` with:
```elixir
%{
  teams_handles: [String.t()],
  slack_handles: [String.t()],
  telegram_handles: [String.t()],
  owner_labels: [String.t()]
}
```
- Collected from resolved functional contacts: `project_manager`, `product_owner`, `technical_owner` (repo & app), and `backup_contact` (app).
- Deduplicated, trimmed, blank values omitted.

### Dispatcher Formatting
- **Slack (`WebhookDispatcher`)**:
  - If `slack_handles != []`: render a context block `Assigned: <@U0123ABCD> <@jkowalski>` (auto-normalizing leading `@` for usernames vs `<@U...>` for Slack member IDs starting with `U`/`W`).
- **Microsoft Teams (`WebhookDispatcher`)**:
  - Render an Adaptive Card fact/text block `Assigned: ...` and populate `msteams.entities` `<at>handle</at>` entries when valid email/UPN handles are present (compatible with Teams Incoming Webhooks & Power Automate Workflows).
- **Telegram (`TelegramDispatcher`)**:
  - Append HTML-escaped `Assigned: @handle1 @handle2` (auto-prefixing `@` if missing) to the message footer.

### Acceptance Criteria
- Unit tests in `AudienceResolverTest`, `WebhookDispatcherTest`, and `TelegramDispatcherTest` verify mention rendering with handles present and graceful fallback when handles are nil/blank.

---

## 2. Unified Admin Triage: `/admin/domain-registrations` & `/admin/breach-findings` (`ravner-base-d8y`)

### `/admin/domain-registrations`
- Wrapped in `<Layouts.admin_shell>`, added to *Operations & System* sidebar.
- Default query: `Domain.operational_states()` (excludes `:deprecated`, `:decommissioned`, `:abandoned`).
- Controls:
  - Search input (domain name / registrar).
  - Status pills: `All`, `Expired`, `<= 30d`, `<= 90d`, `Healthy`.
  - Toggle: `Include deprecated / abandoned` (default `false`).
  - Inline Lifecycle dropdown + 1-click **Deprecate** button (calls `Domains.update_domain/3` with `actor`).

### `/admin/breach-findings`
- Wrapped in `<Layouts.admin_shell>`, added to *Operations & System* sidebar.
- Controls:
  - Search input (domain / email / source).
  - Operational-only toggle (default `true`, hides findings on `:deprecated`/`:abandoned` domains).
  - Quick link to domain details.

---

## 3. Unified Renewal Calendar (`/admin/renewals`, `ravner-base-7b2`)

### Backend (`Ravner.Domains.Renewals`)
- Pure-Ecto read aggregator returning a unified sorted list of renewal items:
  ```elixir
  %{
    id: String.t(),             # "ssl:123" | "whois:123" | "risk_exception:45"
    kind: :ssl | :whois | :risk_exception,
    domain_id: integer() | nil,
    title: String.t(),          # domain name or exception title
    subtitle: String.t() | nil, # issuer / registrar / target
    expires_at: DateTime.t(),
    days_remaining: integer(),
    lifecycle_state: atom() | nil,
    href: String.t()
  }
  ```
- SSL items use the ADR 0019 **Primary operational** scope (`Apex`, `www.*`, `:priority`).
- WHOIS items use `Domain.operational_states()` with `not is_nil(expiration_date)`.
- Sorted ascending by `expires_at`.

### UI (`/admin/renewals`)
- Placed in `:admin_governance` (`:require_editor`) behind `<Layouts.admin_shell>`, linked from *Operations & System* sidebar.
- Horizon pills: `Overdue` (`< 0d`), `Next 30d` (default), `Next 60d`, `Next 90d`, `All`.
- Type pills: `All`, `SSL Certificates`, `WHOIS Domains` (and `Risk Exceptions` in ADR 0021).
- Summary KPI strip (`Overdue`, `Due <= 14d`, `Due <= 30d`, `Total in window`) + CSV export.
