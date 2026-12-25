# 12. Canonical Repository–Application–Domain Wiring & Unified Scan Resolution

Date: 2026-12-07

## Status
Accepted (Implemented in `v0.22.0`)

## Context
An architectural audit of `ProjectRepository`, `Application`, `Domain`, `RepoScanner`, and `SecretsScanner` at `v0.21.0` revealed five structural disconnects between how Ravner models Digital Landscape ownership and how repository security scans (SCA + Secrets) execute:

1. **Dead `ProjectRepository.application_id` link**:
   - `project_repositories.application_id` exists in the schema and `Application` declares `has_many :repositories`, but `:application_id` is omitted from `ProjectRepository`'s `:create` action and no LiveView or modal (`ApplicationShow`, `AdminLive.Repositories`, `DomainLive.VcsPanel`) ever sets it.
2. **1:N `application_id` cannot model shared repositories across brand/project Applications**:
   - Real-world enterprise setups include shared codebases deployed with feature flags or language/brand configs across multiple Applications and Domains (e.g. a single `storelocator` repository serving multiple brands/shops, or shared ETL/platform codebases). A single FK on `project_repositories` forces duplicating repository records and scans.
3. **`RepoScanner` and `SecretsScanner` only inspect direct `repo.domain_id`**:
   - `RepoScanner.scan_domain_repositories/1` queries `where([r], r.domain_id == ^domain_id)` only, ignoring repositories attached to the domain's `Application` or `Project`.
   - `maybe_record_domain_sca_scan/2` only records `SecurityScan` (`tool: "repo_sca"`) for a single `repo.domain_id`. Repositories attached at the `Project` or `Application` level never appear in domain security reports.
4. **UI vs. Scanner mismatch**:
   - `Inventory.list_all_repositories_for_domain/1` displays direct domain repositories plus project-level fallback repositories (ignoring `application_id`), whereas `RepoScanner` scans only `domain_id`. Users see repositories in the domain UI that are silently skipped when scanning.
5. **Duplicated legacy `Domain.repository_url` field**:
   - `domains.repository_url` is manually synchronized in multiple LiveViews/contexts but never used by scanners, creating drift whenever repositories are reassigned or unlinked.

## Decision

We will establish a single canonical relationship model and resolution contract across Governance, UI, and Security Scanning:

1. **Many-to-Many `Application ↔ ProjectRepository` (`application_repositories`)**:
   - Introduce an Ash join resource `Ravner.Inventory.ApplicationRepository` backed by `application_repositories` (`application_id`, `project_repository_id`, optional `role` e.g. `"primary"`, `"frontend"`, `"backend"`, `"service"`, `"infra"`, unique index on `[:application_id, :project_repository_id]`), matching Ravner's existing BDAT join pattern (`ApplicationValueStream`, `ApplicationCapability`, `ApplicationExternalService`).
   - Migrate any non-nil `project_repositories.application_id` values into `application_repositories` and expose `many_to_many :repositories` on `Application` and `many_to_many :applications` on `ProjectRepository`.
   - Preserve optional direct `project_repositories.domain_id` as a lightweight shortcut for standalone landing pages/domains without an `Application`, and `project_repositories.project_id` for project-level inventory grouping.

2. **Single Canonical Resolver (`Inventory.resolve_repositories_for_domain/1`)**:
   - Both UI and scanners (`RepoScanner`, `SecretsScanner`, `SbomSerializer`, `DomainLive.VcsPanel`, `DomainLive.SecurityReport`) must resolve a domain's repositories through one function with deterministic precedence and deduplication by `repo.id`:
     1. Repositories linked to `domain.application_id` via `application_repositories` (primary BDAT path).
     2. Repositories linked directly to `domain.id` (`r.domain_id == domain.id`).
     3. Project-level fallback repositories (`r.project_id == domain.project_id` with `is_nil(r.domain_id)` and no application links).

3. **Single Source of Truth for Repository Vulnerabilities & Secrets (Zero CVE Inflation)**:
   - `project_repository_vulnerabilities` and `project_repository_secrets` remain the **sole source of truth** per repository. A repository serving 5 domains is scanned **once**, producing 1 set of vulnerability/secret records.
   - Do **not** fan-out/duplicate `scan_findings` rows into every domain served by a shared repository (which would inflate portfolio CVE counts by `× domains` and leave stale findings when domains move between applications).
   - Instead, `DomainLive.SecurityReport` and `Ravner.Governance.RiskScore` query `project_repository_vulnerabilities` and `project_repository_secrets` live for `Inventory.resolve_repositories_for_domain(domain)`.

   - **Amendment (2026-12-25): unassigned project repositories are pointed at, not attributed.** The resolver still returns them (tagged `:project`), so they are listed and scanned from the domain. Their findings are not counted in the domain's card, report or risk score (`Inventory.resolve_assigned_repositories_for_domain/1`). The domain shows a notice with their counts and a link to the project. Portfolio, compliance and project totals add them once (`SecurityScans.unassigned_repository_findings/1`).

4. **UI Wiring & Legacy `Domain.repository_url` Alignment**:
   - Add repository link/unlink management to `OwnershipLive.ApplicationShow` (alongside Domains, Datastores, and External Services) and display linked Applications in `AdminLive.Repositories`.
   - Surface inherited application repositories clearly in `DomainLive.VcsPanel` and `DomainLive.SecurityReport` (showing whether each repository is linked via `Application`, `Domain`, or `Project`).
   - Treat `Domain.repository_url` as a derived display fallback rather than a write-authoritative source of truth.

## Consequences

### Positive
- One repository can cleanly serve multiple domains (via 1 `Application`) AND multiple brand/project `Application`s (via `application_repositories`), with zero duplicate repository rows or duplicate OSV/VCS scans.
- Complete parity between what a user sees on a Domain/Application page and what `RepoScanner`, `SecretsScanner`, `SBOM`, and `RiskScore` evaluate.
- Portfolio security dashboards report accurate unique repository CVEs and secrets without domain-count multiplication.
- Consistent BDAT architecture across all `Application` associations.

### Trade-offs & Guardrails
- Introducing `application_repositories` requires an additive migration and updating `Application` preloads (`:repositories`) to traverse the join table.
- Existing `repo_sca` `SecurityScan` history rows remain readable for backwards compatibility, while live repository vulnerability/secret panels read directly from `project_repository_vulnerabilities` and `project_repository_secrets`.
- All governance writes (`ApplicationRepository` create/destroy) remain behind `Ash.Policy.Authorizer` and `AshRunner.execute/6` (respecting the Stop Line).
