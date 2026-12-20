# Scan results correctness audit

**Date:** 2026-12-20
**Scope:** how Ravner displays and persists security scan results
**Base:** `cc7e31e` (0.42.0); checked against `main` at `8327953`, one commit later
**Method:** static analysis only. Tests were not run.
**Tracking:** epic `ravner-base-9e4`, children `ravner-base-9e4.1` to `.6`

## Verdict

The system shows wrong scan results in several independent ways.

There is no single definition of "active findings". Four surfaces count different sets:

- unified (report and card)
- card (without breach)
- risk score
- portfolio (dashboard, executive, compliance)

Also:

- the domain card goes stale after the domain's own scan
- partial or failed scans can show "clean" and delete real findings, both in the view and in the database
- coverage tracking exists, but only the CVE phase sets it honestly

## 1. Domain card (domain_live/show.ex)

1. **Card stays stale after own scan.** `{:scan_done, :security_scan, {:ok, _}}` only reloads domain, risk and coverage. It does not call `refresh_security_scan_assigns` (`scan_coordinator.ex:391-401`, `show.ex:448-450`). Chips and badges are only saved by a race with the 250 ms debounce after the last `scan_progress`. Example: a scan finds its first critical, flash says "completed", risk drops, but the card still says "No vulnerabilities or exposures detected". On scan error, nothing reloads and the failed card never appears.
2. **Repo scan diverges risk from chips.** `vcs_repo_changed` refreshes only the domain (`show.ex:396-399`). Link and unlink of a repo do not recalculate risk. Deleting a scan does the reverse: chips are fresh, risk is stale.
3. **External scan never updates an open card.** There is no PubSub for security scans. The runner only writes to the pid that started it. The index handles `{:security_scan_done}`, but nothing broadcasts it.
4. **Card says "clean" while a hot breach critical exists.** `hudson_rock` is excluded from `card_findings` but counted in the header badges, the report and the risk score. Result: badge "1 critical" next to "no vulnerabilities". Same for coverage gaps, and for a latest scan that failed (failed is shown only when there is no completed scan). A domain with only repo or breach findings shows "No vulnerability scan yet". Info-only findings give chips 0/0/0/0.

## 2. Writing and status (fake "clean", deleted truth)

5. **Critical: secrets auto-close active secrets.** A VCS error while fetching secret files is treated as "file missing". Then every active secret outside the fetched set is auto-resolved (`secrets_scanner.ex:301-312, 365-380`).
6. **Critical: partial SCA run deletes prior CVEs.** Unconditional delete plus insert, also on lookup error, unparsable lockfile, or missing lockfile. The run can be marked `clean` (`repo_scanner.ex:334-403`, `assessment.ex:106-122`).
7. **High: coverage always "ok" for light scans.** http, curated, tls and port report `ok`. Phase errors become `{:ok, []}` (`security_runner.ex:369-382`, `curated_probes.ex:482-511`, `port_probe.ex:104-122`). A completed scan with "Clean" removes prior real findings through the phase merge.
8. **High: breach lookup false clean.** A 200 with broken JSON, an empty 404, or `users` between 1 and 50 is reported as "Clean" and evicts the previous finding (`breach_lookup.ex:33-76`).
9. **High: reappearing secret stays resolved.** The upsert does not change status, so a regression after a fix is invisible (`secrets_scanner.ex:356-363`).
10. **High: external redirect writes to the wrong domain.** Findings, tech and CVEs of domain B (redirect target) are saved on scanned domain A (`http.ex:31-84`, `security_runner.ex:303-315`). An unreachable host produces false "Missing HSTS/CSP" findings (`tls_header_audit.ex:42-49, 305-312`).
11. **No scan reads as clean** in the report, dashboard and compliance. Compliance passes vulnerability and secrets checks when there are zero scans.

## 3. Four versions of the truth (aggregation, counts, risk)

12. **High: portfolio, executive, snapshot and compliance use only the last scan.** No phase merge, no live repo data, shadow rows, duplicate osv and repo entries. Switching light and heavy scans drops findings from the portfolio and distorts the trend. Compliance adds `repo_stats`, so one CVE counts twice. The landing page counts critical and high across the whole scan history, so it grows instead of falling after a fix.
13. **High: headers dimension in risk score is dead.** The map has 4 keys with `nil` values, and Scoring checks `Map.has_key?` (`http.ex:427-438`, `scoring.ex:172-184`). Missing HSTS/CSP means no penalty, yet the dimension is shown as measured.
14. **High: repo score uses cached counts.** It reads cached counters and synthetic `critical-N` keys, so per-CVE dedup never works. A CVE in both repo and osv is penalised twice. Shadow repo_secrets are penalised in vulnerabilities and secrets at once. `accepted_risk` counts like active. `low` never costs anything.
15. **High: secrets without SCA scan are invisible to score.** Grade N/A "no scans" with critical secrets present. SCA without a secrets scan means secrets are measured as clean.
16. **High: project fallback is additive.** Every repo in a project without `domain_id` lands on every domain of that project, so a sibling service's CVEs appear everywhere. Recalculation after a repo scan skips fallback domains. Delete, link, unlink and project change do not recalculate, so the grade goes stale.
17. **High: phase merge and retention.** naabu and nuclei findings without `source` end up in a `scanner` bucket and hang around for light scans with no TTL. The merge reads 10 scans but prune keeps 5, so critical findings vanish from retention, not from measurement.
18. **Medium: counts do not match lists.** info and unknown appear in the list but in no count bucket. Severity `moderate` and `none` crash `Policy.rank`, so such a repo cannot be scanned. CVE dedup only by cve or osv_id, with no aliases and no package. Duplicates from batch insert are not deduplicated. `exposed_secrets` uses a title heuristic. Two opposite risk scales (/100) with no direction marked. API and MCP do not expose findings, severity or risk.
19. **Report tabs are not a partition.** `osv.dev` sits outside the CVE tab. nuclei only in "All". Breach works only thanks to `heat`. Heat defaults to green "CLEAN". Severity pills ignore search. Search runs over `inspect(detail)`.

## Statuses

`scan_findings` and repo vulnerabilities have no active or resolved status. "Active" means "from the winning scan of the phase" or "every row in the table". Secrets and breach have statuses, but transitions are wrong (points 5, 8, 9).

## Tests

- Consistency (3 tests) covers osv and repo dedup and secrets.
- Merge (2 tests) covers basic phase merge.

Missing:

- portfolio vs unified on the same data
- hudson_rock across surfaces
- failed or missing scan is not clean
- card refresh after scan_done, repo change, external scan
- tab mapping
- compliance pass without scans

## Fix ranking

Each rank is a bead under `ravner-base-9e4`.

1. **Card** (points 1-4): refresh assigns on scan_done (ok and error), vcs_repo_changed and delete. Per-domain PubSub for external scans. Consistent card and badges. → `ravner-base-9e4.1`, `ravner-base-9e4.2`
2. **Data loss** (points 5-6): a fetch or lookup error is not absence. Partial SCA and secrets runs must not close or delete prior results. → `ravner-base-9e4.3`
3. **Coverage honesty** (points 7-9): phase error is not ok. Breach parse error is not clean. Coverage honest for all phases. Reappearing secret is reopened. → `ravner-base-9e4.4`
4. **Single truth** (points 10-17): one canonical unified aggregation for portfolio, compliance, executive, snapshot and score. Score from live rows, dedup per CVE, headers by value, secrets independent of SCA. Event-driven recalculation with the resolver reversed. Correct redirect domain. Phase-aware prune. → `ravner-base-9e4.5`
5. **Hygiene** (points 18-19): `source` on every finding. Prune aware of phases. Severity validated on write (moderate to medium, none and unknown explicit). Report tabs as a partition. API and MCP expose findings. → `ravner-base-9e4.6`

Ranking 5 also covers "no scan is never clean on any surface", which belongs to points 11 and 15 and is tracked in `ravner-base-9e4.5`.

## Verification (2026-12-20, re-run on origin/develop)

The first pass ran against `8327953`, which was stale. `origin/develop` and `origin/main` have identical trees, and the verdicts below are checked against that tree. Several findings were already addressed upstream (per-phase coverage, phase merge, lockfile assessment with `scan_incomplete` → BLOCK, card chips from unified findings). The table records what remained.

| Points | Verdict on develop | State |
| --- | --- | --- |
| 1 | confirmed: card not reloaded after own scan; error path did not reload | fixed: security scan_done refreshes the card; reloads refresh the card |
| 2 | confirmed: repo change did not refresh card or recalc risk; scan delete did not recalc | fixed: recalc and reload on repo change; `delete_scan/1` recalcs and broadcasts |
| 3 | confirmed: no PubSub for security scans | fixed: broadcast on finalize, failure and delete; domain page subscribes |
| 4 | confirmed: chips read a per-scan list that excluded hudson_rock while badges counted it | fixed: chips and empty state use the same severity counts as the badges |
| 5 | confirmed: failed secret file fetch treated as missing, then auto-resolve | fixed: only confirmed present or absent files resolve secrets |
| 6 | partly upstream: lockfile fetch errors and `scan_incomplete` → BLOCK already in place; repo-level "not found" matched as absent; incomplete scans deleted prior CVE rows | fixed: file-absent predicate everywhere; incomplete scans keep prior CVE rows |
| 7 | CVE phase fixed upstream (coverage per phase, merge). Curated probes recorded as ok on error | fixed for curated probes: errored phase keeps earlier findings. TLS and port phases still always report ok |
| 8 | confirmed: 200 with unreadable body = clean; users not counted in heat | fixed. Empty-body 404 kept as clean (open question) |
| 9 | confirmed: upsert did not reopen resolved secrets | fixed |
| 13 | confirmed: nil header values counted as present in scoring | fixed in `Scoring` |
| 17 | `limit(10)` merge exists upstream; retention still keeps 5 completed scans | open, see `ravner-base-9e4.6` |
| 18 | `moderate`/`none` crash not reproduced: `CveLookup.map_severity/1` normalises to `medium` | not reproduced |
| 10, 11, 12, 14, 15, 16, 19 | not re-verified in this pass | open, see `ravner-base-9e4.5` and `.6` |

Tests: `mix test` on this branch, 1190 tests plus the new regression tests, 0 failures. The light pipeline phase-failure path itself has no automated test (phases are private and need network mocks).

## Open questions

- Hudson Rock: empty-body 404 is still treated as clean (existing tested contract). Confirm the API contract before changing it.
- Light pipeline phase-failure path has no automated test yet.
- Resolved: an incomplete repo scan keeps prior CVE rows (only rows it re-derives are refreshed). A later complete scan replaces them. Failed or incomplete scans never read as clean.
