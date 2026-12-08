# Compliance Readiness View & 1-Click Remediation (Spec — ADR 0023)

Target release: **`v0.33.0`**

## 1. Compliance Evaluator (`Ravner.Governance.ComplianceEvaluator`, `ravner-base-ph4`)

### Control Struct Shape
```elixir
%{
  id: String.t(),
  pillar: String.t(),
  title: String.t(),
  frameworks: %{
    iso27001: String.t() | nil,
    nis2: String.t() | nil,
    dora: String.t() | nil
  },
  status: :pass | :partial | :fail,
  evidence: String.t(),
  remediate_label: String.t(),
  remediate_href: String.t()
}
```

### Scoring Formula
- `:pass` = `100`, `:partial` = `50`, `:fail` = `0`.
- `overall_score = round(sum(scores) / length(controls))`.
- Framework filtering (`"all" | "iso27001" | "nis2" | "dora"`) filters controls where `frameworks[fw] != nil` and recomputes the framework-specific readiness percentage.

---

## 2. `/admin/compliance` UI (`ravner-base-3az`)
- Route: `live("/compliance", AdminLive.Compliance, :index)` in `:admin_governance` (`:require_editor`).
- Sidebar link: *Operations & System* -> **Compliance Readiness** (`hero-clipboard-document-check`).
- Controls:
  - Framework tabs: `All Controls`, `ISO 27001:2022`, `NIS2`, `DORA`.
  - Status filter pills: `All`, `Failing`, `Partial`, `Passing`.
  - Export buttons: **Export Audit Pack (Markdown)** and **Print / PDF**.

---

## 3. 1-Click Remediation & Weekly Digest Toggle (`ravner-base-8py`)
- `/admin/risk-exceptions`: reads `target_type`, `target_id`, `finding_ref`, `title` in `handle_params/3` and automatically opens the pre-filled form when `finding_ref` is present.
- `ApplicationShow`: Readiness Gaps list displays **Accept Risk** link (to `/admin/risk-exceptions?...`) and **Create Ticket** button when Jira or GitHub Issues is ready (displaying the external ticket badge once created).
- `/admin/settings/notifications`: adds a **Weekly Executive Digest** toggle card (`phx-click="toggle_weekly_digest"`) updating `DeliverySettings.set("weekly_digest_enabled", "true" | "false")`.
