# Application Topology, Dependencies & Documentation Governance

This guide documents Ravner's BDAT application topology rules, multi-app domain routing (`application_domains`), internal application dependencies (`application_dependencies`), code custody (`internal` vs `agency`), and multi-link documentation governance.

See also:
- [ADR 0012: Canonical Repository–Application–Domain Wiring](adr/0012-canonical-repository-application-domain-wiring-and-scan-resolution.md)
- [ADR 0013: Multi-App Domain Topology, Dependencies & Documentation Governance](adr/0013-multi-app-domain-topology-dependencies-and-documentation-governance.md)

---

## 1. Full Topology Graph

```mermaid
flowchart LR
  P[Project] -->|1:N| A1[Application: Storefront]
  P -->|1:N| A2[Application: Headless Magento]
  P -->|1:N| A3[Application: pim-plug ETL]

  A1 <-->|"M:N application_domains (/, primary)"| D[Domain: brand.example.com]
  A2 <-->|"M:N application_domains (/shop, path_proxy)"| D

  A1 -->|"application_dependencies (headless_backend)"| A2
  A1 -->|"application_dependencies (etl_datasource)"| A3

  A1 <-->|"M:N application_repositories (frontend, infra)"| R1[Repo: storefront-web / terraform]
  A1 -->|1:N| DOC[Documentation Links: Confluence, Runbook]
```

---

## 2. Modeling Heuristics (When to Split into Two Applications)

| Question | Recommended Model |
|---|---|
| **Frontend + Backend tightly coupled** (1 owner/agency, backend serves only this front) | **1 `Application`** with multiple repositories (`role: "frontend"`, `role: "backend"`, `role: "infra"`) |
| **Shared Backend / Headless CMS / ETL** (e.g., Headless Magento, Payload, `pim-plug`) serving multiple fronts OR owned by a different team/agency/SLA | **Separate `Application`s** linked via `application_dependencies` (`headless_backend`, `etl_datasource`, `api`, `webcomponent`) |
| **Multiple apps on one domain** (e.g., `/` Payload + `/shop` Magento + embedded Storelocator WebComponent) | **1 `Domain`** linked to multiple `Application`s via `application_domains` (`mount_path` + `role`) |
| **Terraform / IaC repository** | Attached to the `Application` via `application_repositories` with `role: "infra"` |
| **Agency-managed app (no internal Git repo)** | `Application` with `code_custody: :agency` (no repo required; excluded from "Internal without repo" gap alerts) |

---

## 3. Domain-First Access (`DomainLive.Show`)

Because incident response and stakeholder inquiries usually start from a domain name, `DomainLive.Show` surfaces application context directly without duplicating full edit forms:

- **Serving Applications** (Governance tab): lists all attached `Application`s with `mount_path`, `role`, `code_custody`, `documentation_status`, clickable Confluence/runbook documentation links, upstream dependencies, and `+ Attach Application` / `Detach` actions.
- **`VcsPanel`**: displays repositories inherited from **all** serving applications with provenance badges (`App: <name> • <role>`).
- **`SecurityReport` & `RiskScore`**: automatically aggregate live vulnerabilities and active secrets across all repositories of all applications serving the domain (single source of truth in `project_repository_vulnerabilities` / `project_repository_secrets`, zero CVE inflation).
