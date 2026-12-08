# 26. Security Scanning Consistency, Deduplication & Single Source of Truth

Date: 2026-12-08

## Status
Accepted (Implementation on `feature/v0.36-security-scanning-consistency-and-deduplication`)

## Context
An operational audit of Ravner's security scanning pipeline identified several root causes of duplicate findings and inconsistent counts across domain scans and repository scans:

1. **Repository scans overwrote domain surface scans**: `Ravner.SecurityScans` included `"repo_sca"` in `@security_tools` and used `limit(1)` in `latest_security_scan/1`. Running a repository scan inserted a `tool: "repo_sca"` row into `security_scans`, causing all findings from the domain's `light_scan` (TLS, HTTP headers, ports, exposure probes, passive CVEs) to disappear until the domain was rescanned. Conversely, `tool: "repo_secrets"` was not in `@security_tools` or `@breach_tools`, so `prune_old_scans/1` immediately deleted it after creation.
2. **Duplicate CVEs between passive `osv_cve` and lockfile `repo_sca`**: `SecurityReport` concatenated domain `scan_findings` with `live_repo_findings` without deduplicating overlapping CVE IDs, double-counting the same vulnerability in severity counters.
3. **Divergent severity counts across views**: `SecurityReport` merged live repository vulnerabilities and secrets, whereas `SecurityScans.severity_counts_for_domain/1` only read `security_scans`, producing different Critical/High counts on `/domains/:id/security` vs `/domains/:id` and `/dashboard`.
4. **Stale secrets & UI categorization gaps**: `SecretsScanner` only upserted newly found secrets without auto-resolving previously active secrets removed from code; a single line could match both a specific regex rule and `high_entropy_secret`; and `SecurityReport` did not categorize `source: "repo_secrets"` under the `Exposures` tab.
5. **Passive CVE confidence & silent OSV failures**: `CveLookup` mapped bare HTTP server headers (`nginx`, `apache`, `php`, `wordpress`) to distro ecosystems (`Debian`, `Bitnami`) without marking distro-backport confidence, and swallowed network exceptions as `{:ok, []}` (false clean).

## Decision

1. **Decouple `security_scans` from repository tables (`ravner-base-jli`)**:
   - `security_scans` / `scan_findings` strictly store domain surface scans (`light_scan`, `security_scan`, `naabu`, `nuclei`, `breach_lookup`). Remove `"repo_sca"` from `@security_tools` and stop `RepoScanner` / `SecretsScanner` from writing duplicate shadow scans into `security_scans`.
   - `project_repository_vulnerabilities` and `project_repository_secrets` remain the single source of truth for repository SCA and secrets.
2. **Canonical Unified Domain Findings & Deduplication (`ravner-base-pop`)**:
   - Introduce `Ravner.SecurityScans.unified_findings_for_domain/1` combining the latest domain surface scan, latest breach scan, and live repository vulnerabilities/secrets (resolved via `Inventory.resolve_repositories_for_domain_with_source/1`).
   - Deduplicate overlapping CVEs by normalized `cve_id` / `osv_id`: when both lockfile `repo_sca` and passive `osv_cve` detect the same CVE, retain the higher-precision `repo_sca` finding.
   - Drive both `SecurityReport` and `SecurityScans.severity_counts_for_domain/1` from this single unified source.
3. **SecretsScanner Auto-Resolve, Single-Line Dedup & Exposures Tab (`ravner-base-a67`)**:
   - Auto-mark previously `"active"` secrets in `project_repository_secrets` as `"resolved"` (with `resolved_at`) when they are no longer present in a clean/updated repository scan, while preserving `"false_positive"`.
   - Skip `high_entropy_secret` on any line that already matched a concrete credential pattern rule.
   - Classify `source: "repo_secrets"` under `Exposures` with category label `"Repo Secret"` in `SecurityReport`.
4. **CveLookup Confidence & Non-Silent Error Signaling (`ravner-base-8fo`)**:
   - Tag distro-mapped passive CVEs (`Debian`, `Bitnami`) with `"confidence" => "low"` and an advisory note explaining potential OS backports; tag direct package ecosystems with `"confidence" => "medium"`.
   - Propagate OSV lookup errors (`{:error, reason}`) instead of returning false-clean `{:ok, []}`, and record a non-fatal warning in `SecurityRunner` when OSV is unreachable.

## Consequences
- Running a repository scan never erases domain surface findings (TLS, headers, ports, probes), and running a domain scan never erases repository SCA/secrets.
- Every view (`SecurityReport`, `DomainShow`, `Dashboard`, `RiskScore`) reports consistent, deduplicated vulnerability and secret counts.
- Removed secrets automatically resolve on rescan, and distro-mapped passive CVEs are clearly labeled as low-confidence advisories.
