# Repository, Application & Domain Wiring Architecture

This document defines the canonical relationship graph connecting `Project`, `Application`, `Domain`, and `ProjectRepository`, and specifies how security scanners (`RepoScanner`, `SecretsScanner`), SBOM generation, and UI views resolve repositories without duplication.

See also: [ADR 0012: Canonical Repository–Application–Domain Wiring & Unified Scan Resolution](adr/0012-canonical-repository-application-domain-wiring-and-scan-resolution.md).

---

## 1. Canonical Relationship Graph

```mermaid
flowchart LR
  P[Project] -->|1:N project_id| A[Application]
  P -->|1:N project_id| R[ProjectRepository]
  A -->|1:N application_id| D[Domain]
  A <-->|M:N application_repositories| R
  D -.->|optional 1:N shortcut domain_id| R
  R -->|1:N| V[project_repository_vulnerabilities]
  R -->|1:N| S[project_repository_secrets]
```

### Supported Enterprise Topologies

| Topology | How It Maps in Ravner | Example |
|---|---|---|
| **1 Project → N Repositories** | `project_repositories.project_id` | *E-commerce* project owns `web`, `api`, `etl`, `infra` repos |
| **1 Application → N Repositories** | `application_repositories` (M:N) | *Storefront* app uses `storefront-web` + `storefront-api` |
| **1 Repository → N Domains** | Domains share `domain.application_id`, which links to the repo | `storefront-web` serves `sklep.pl`, `shop.de`, `shop.fr` |
| **1 Repository → N Applications** | `application_repositories` (M:N) | Shared `storelocator` repo (feature-flagged per brand/locale) linked to *Storelocator Brand A* and *Storelocator Brand B* |
| **Standalone Domain (no App)** | Direct `project_repositories.domain_id` shortcut | Simple campaign landing page `promo.example.com` |

---

## 2. Unified Resolution Contract (`Inventory.resolve_repositories_for_domain/1`)

Every consumer that needs the repositories backing a domain — **UI, `RepoScanner`, `SecretsScanner`, `SbomSerializer`, and `RiskScore`** — must call `Inventory.resolve_repositories_for_domain(domain)` instead of writing custom `domain_id` queries.

### Precedence & Deduplication

1. **Application repositories** (`:application`): all `ProjectRepository` records linked to `domain.application_id` via `application_repositories`.
2. **Direct domain repositories** (`:domain`): all `ProjectRepository` records where `r.domain_id == domain.id`.
3. **Project fallback repositories** (`:project`): `ProjectRepository` records where `r.project_id == domain.project_id`, `is_nil(r.domain_id)`, and no `application_repositories` links exist.

Results are deduplicated by `repo.id` (preserving the highest-priority link source when a repository matches multiple paths).

---

## 3. Single Source of Truth for Security Findings

- **Scan once per repository**: `RepoScanner.scan_repository/2` fetches manifests, correlates CVEs via OSV.dev (`CveCache`), runs `SecretsScanner`, and writes results strictly to `project_repository_vulnerabilities` and `project_repository_secrets` (plus summary counters on `project_repositories`).
- **No `scan_findings` fan-out**: Do not duplicate repository CVEs into `scan_findings` for each domain served by a shared repository. Multiplying findings by domain count distorts portfolio metrics and leaves orphaned findings when domains change applications.
- **Live read on Domain Security Report & Risk Score**:
  - `DomainLive.SecurityReport` displays live vulnerabilities and secrets for all repositories returned by `Inventory.resolve_repositories_for_domain(domain)`, labeled with their link provenance (`Application`, `Domain`, or `Project`).
  - `RepoScanner.scan_domain_repositories/1` scans all repositories resolved by `Inventory.resolve_repositories_for_domain(domain)` (deduplicated by `repo.id`).
  - Portfolio dashboards count unique repository vulnerabilities and secrets directly from `project_repositories` / `project_repository_vulnerabilities` / `project_repository_secrets`.

---

## 4. Governance & Stop Line Compliance

- `Ravner.Inventory.ApplicationRepository` is an Ash resource under `Ravner.Inventory.AshDomain` with `Ash.Policy.Authorizer` (`:admin` / `:editor` writes, `ScopeReadCheck` reads) and writes routed through `Ravner.Governance.AshRunner`.
- `project_repository_vulnerabilities` and `project_repository_secrets` remain pure Ecto runtime ingestion tables (high-volume scanner output — below the Stop Line).
