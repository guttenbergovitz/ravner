# NIS2 / DORA / ISO 27001 vs Ravner evidence

Status: **DRAFT for review.** Bead `ravner-base-qla`.
Method: read `ComplianceEvaluator` (16 controls, their clause mappings) and `ComplianceScope` (applicability bases). Requirement texts are from working knowledge. **Not yet checked against the official Official Journal text.** Article sub-paragraph letters marked *verify* need checking before anyone relies on them.
Status legend: `evidenced` = Ravner collects live or config data that proves it · `partial` = some signal, not the requirement · `manual` = tool cannot show it, needs a process or document · `n/a` = out of scope for the entity type.

## 1. Controls as implemented

| # | Control id | Pillar | Evidence kind | ISO | NIS2 | DORA |
|---|---|---|---|---|---|---|
| 1 | asset_inventory | Inventory & ownership | data coverage (triage) | A.5.9, A.5.10 | 21(2)(a) | Art. 8 |
| 2 | critical_app_owners | Inventory & ownership | data (app owner fields) | A.5.9, A.5.2 | 21(2)(a) | Art. 8(4) |
| 3 | ssl_hygiene | Crypto & transport | live telemetry (cert scans) | A.8.24 | 21(2)(h) | Art. 9(3) |
| 4 | vulnerability_management | Vulnerability | live scan telemetry | A.8.8 | 21(2)(e) | Art. 10 |
| 5 | secret_leakage | Vulnerability | repo scan telemetry | A.8.24, A.8.28 | 21(2)(e) | Art. 9(4) |
| 6 | uptime_availability | Resilience | live monitoring | A.5.29, A.5.30 | 21(2)(c) | Art. 11 |
| 7 | alert_routing | Incident | config (ChatOps status) | A.5.24, A.5.25 | 21(2)(b) | Art. 17 |
| 8 | supply_chain_docs | Supply chain | data (runbook fields) | A.5.19, A.5.22 | 21(2)(d) | Art. 28 |
| 9 | oidc_sso | Access | config (SSO status) | A.5.15, A.8.5 | 21(2)(j) | Art. 9(4)(c) |
| 10 | rbac_directory_sync | Access | data (user-to-person links) | A.5.18, A.8.2 | 21(2)(i) | Art. 9(4)(c) |
| 11 | risk_exception_hygiene | Governance | process records | A.5.1, cl. 6.1.3 | 21(2)(a) | Art. 6 |
| 12 | drift_and_trends | Change & audit | telemetry + snapshots | A.8.9, A.8.16 | 21(2)(b) | Art. 10(2) |
| 13 | sbom_coverage | Supply chain | repo scan telemetry (dependency evidence) | A.5.21 | 21(2)(d) | Art. 28 |
| 14 | kev_remediation | Vulnerability | threat intel (CISA KEV) + scan | A.8.8 | 21(2)(e) | Art. 9 |
| 15 | license_compliance | Supply chain | repo scan telemetry (licence check) | A.5.32 | 21(2)(d) | Art. 28 |
| 16 | iac_hygiene | Configuration | repo scan telemetry (IaC check) | A.8.9 | 21(2)(e) | Art. 9 |

Controls 13–16 were added with `ravner-base-ju1.18`. Their clause mappings are recorded here but have **not yet had a mapping audit** (section 2); treat them as proposed until it is done.

## 2. Mapping audit (each existing clause)

Verdict: **OK** = mapping fits the evaluated signal. **Fix** = wrong or overstated. **Weak** = defensible but overstated.

| Control | Mapping | Verdict | Reason |
|---|---|---|---|
| asset_inventory | 21(2)(a) | Weak | Asset management is 21(2)(i). Asset list also fits (i). Keep (a) only for risk-analysis basis. |
| critical_app_owners | 21(2)(a) | Weak | Ownership fits (i) and governance (a). Keep, add (i). |
| ssl_hygiene | 21(2)(h) | OK | Crypto policy is (h). Evidence is TLS certificate state only, not a crypto policy. Status must say that. |
| vulnerability_management | 21(2)(e) | OK | Vulnerability handling is (e). Scanner data only, no disclosure process. |
| secret_leakage | 21(2)(e) | Weak | Hardcoded secrets are access/crypto hygiene; (e) fits development security. Keep (e), add (h) or (i). |
| uptime_availability | 21(2)(c) | Weak | Monitoring is an input to BCM, not backup, DR or crisis management. Status partial. |
| alert_routing | 21(2)(b) | OK | Incident handling is (b). Only proves a channel exists, not that incidents are handled. |
| supply_chain_docs | 21(2)(d) | **Fix** | Runbook documentation is not supplier security. Map to (c) and (a). Supply chain (d) needs a supplier list and due diligence, which Ravner lacks. |
| oidc_sso | 21(2)(j) | **Fix** | SSO is not MFA. (j) is MFA and secured comms. Evidence should map to (i) access control, and (j) only if MFA enforcement is shown. |
| rbac_directory_sync | 21(2)(i) | OK | Access control and HR-linked account lifecycle. Status partial (no joiner/leaver evidence). |
| risk_exception_hygiene | 21(2)(a) | OK | Risk acceptance is part of risk-management policy. Process evidence, status partial. |
| drift_and_trends | 21(2)(b) | **Fix** | Infrastructure drift is change management (e) or effectiveness review (f). Not incident handling. |
| DORA Art. 10 (vulnerability) | Art. 10 | **Fix (verify)** | Art. 10 is detection of anomalous activity. Vulnerability work belongs to Art. 9 (ICT systems protection). |
| DORA Art. 10(2) (drift) | Art. 10(2) | **Fix (verify)** | Same. Drift belongs to Art. 9 change control. |
| DORA Art. 9(4)(c) (SSO, RBAC) | Art. 9(4)(c) | Verify | Confirm the sub-paragraph covers access control and authentication. |
| DORA Art. 28 (docs) | Art. 28 | Weak | Art. 28 is third-party risk. Runbook docs are not third-party evidence. Move to Art. 8 / Art. 11. |

## 3. NIS2 Art. 21(2) requirement matrix

| Measure | Requirement (short) | Ravner evidence | Status | Gap / note |
|---|---|---|---|---|
| (a) | Risk analysis and information-system security policies | risk exceptions (time-bound), asset classification, risk score per domain | partial | No written policy or risk-analysis record in the tool. |
| (b) | Incident handling | alert routing config, drift events, snapshots | partial | No incident records, no triage timeline, no 24 h / 72 h reporting workflow (Art. 23). |
| (c) | Business continuity, backup, DR, crisis mgmt | uptime monitoring | partial | Monitoring only. No backup, restore test, DR plan or crisis process. |
| (d) | Supply chain security | runbook field on apps | manual | No supplier register, no due diligence, no contract clauses. |
| (e) | Acquisition, development, maintenance, vulnerability handling and disclosure | scanner telemetry (vulns, secrets) | partial | Covers detection and remediation counts. No disclosure policy, no secure SDLC evidence. |
| (f) | Effectiveness assessment of measures | snapshots, executive report, drift trends | partial | Trend data exists. No internal audit or test programme. |
| (g) | Basic cyber hygiene and training | none | manual | No training records. Could add: user training completion field. |
| (h) | Cryptography and encryption policy | TLS certificate hygiene | partial | Shows certs valid, not that a crypto policy exists or algorithms are approved. |
| (i) | HR security, access control, asset management | asset inventory, RBAC user-person integrity, directory sync | partial | Good for access and assets. No joiner/leaver or background-check evidence. |
| (j) | MFA / continuous auth, secured comms, secured emergency comms | SSO status | manual | SSO is not MFA. No MFA enforcement check, no emergency comms evidence. |

Also outside 21(2) but in NIS2: Art. 20 (management body accountability and training), Art. 23 (reporting timelines). Both **manual**.

## 4. DORA pillars (relevant articles, scope permitting)

| Area | Articles | Ravner evidence | Status |
|---|---|---|---|
| ICT risk framework and asset identification | Art. 5, 8 | asset inventory, owners | partial |
| Protection and prevention | Art. 9 | TLS, secrets, RBAC, SSO | partial |
| Detection | Art. 10 | drift events (wrong article in mapping, see §2) | partial |
| Response and recovery | Art. 11 | uptime monitoring | partial |
| Incident management and reporting | Art. 17–19 | alert routing only | manual |
| Digital operational resilience testing | Art. 24–27 | none (scanner runs are not TLPT) | manual |
| Third-party ICT risk | Art. 28–30 | none | manual |
| Information sharing | Art. 45 | none | n/a (optional) |

## 5. ISO 27001:2022 clauses in the mapping

| Clause | Topic | Evidence | Status |
|---|---|---|---|
| A.5.1 / cl. 6.1.3 | Policies, risk treatment | risk exceptions | partial |
| A.5.21 | ICT supply chain security | repo dependency evidence (SBOM coverage) | partial (proposed, not yet audited) |
| A.5.32 | Intellectual property rights | licence classification | partial (proposed, not yet audited) |
| A.5.2 | Information security roles | owner fields | partial |
| A.5.9, A.5.10 | Asset inventory, acceptable use | inventory, classification | partial (no acceptable-use evidence) |
| A.5.15, A.5.18 | Access control, access rights | SSO, RBAC sync | partial |
| A.5.19, A.5.22 | Supplier security, monitoring | runbook docs | manual |
| A.5.24, A.5.25 | Incident management planning, assessment | alert routing | partial |
| A.5.29, A.5.30 | Disruption, ICT readiness | uptime | partial |
| A.8.2, A.8.5 | Privileged access, authentication | RBAC, SSO | partial |
| A.8.8 | Technical vulnerability management | scanner telemetry | evidenced (scanner-backed) |
| A.8.9, A.8.16 | Configuration mgmt, monitoring | drift, monitoring | partial |
| A.8.24 | Cryptography | TLS | partial |
| A.8.28 | Secure coding | secret scan only | partial |

## 6. Applicability logic (ComplianceScope)

- **NIS2 bases.** Current options: essential (Annex I, large), important (Annex I/II, medium or large), below size threshold, outside sectors. **Issue:** Art. 2(2) and Art. 3 set size-independent categories (e.g. DNS, TLD, certain trust service providers, sole providers of a critical service). A "below size threshold" choice can be wrong for them. Add a note field requirement or an option "size-independent category (Art. 2(2)/Art. 3)". *Verify.*
- **DORA bases.** Options: financial entity (Art. 2), ICT third-party provider, not a financial entity. **Issue:** DORA applies directly to financial entities. ICT third-party providers are reached through contracts (Art. 28–30) and possible designation as critical (Art. 31). Option "ict_third_party_provider" describes a flow-down, not a legal scope. Rename to "serves financial entities (contractual flow-down)". *Verify.*
- **ISO bases.** Voluntary, contract or policy. Not legal scope. OK.

## 7. Proposed mapping model

- Store per-framework clause lists per control: `frameworks: %{iso27001: [...], nis2: [...], dora: [...]}`, with `nil` where the control does not map.
- Framework tabs then show different rows. Today all 12 controls show on all three tabs.
- Each mapping row carries `coverage: :evidenced | :partial | :manual`. Manual rows are listed as gaps, not as passes.
- Corrections in §2 apply before the model change.

## 8. Requirements Ravner cannot evidence (manual or gap)

- Written policies (NIS2 21(2)(a), (h); ISO A.5.1).
- Incident reporting timelines and workflow (NIS2 Art. 23; DORA Art. 19).
- Supplier register, due diligence, contract clauses (21(2)(d); DORA Art. 28–30).
- Training records and management accountability (21(2)(g); Art. 20).
- Backup, restore testing, DR and crisis plans (21(2)(c)).
- MFA enforcement across users (21(2)(j)).
- Digital operational resilience testing (DORA Art. 24–27).

## 9. Follow-up tasks (to create in beads after review)

1. Correct the clause mappings in §2 (`ComplianceEvaluator`), with tests.
2. Per-framework mapping model (§7), tabs show only mapped controls.
3. Add manual gap rows for §8 items, status `manual`.
4. Applicability: add size-independent option and rename DORA provider basis (§6), after legal check.
5. Verify every *verify* item against the Official Journal texts.

## 10. Acceptance check (from bead)

- [x] Every NIS2 Art. 21(2) measure has a documented status (§3).
- [x] DORA and ISO clauses in the mapping have a status (§4, §5).
- [x] Each existing mapping confirmed or corrected with a reason (§2).
- [ ] Applicability basis checked against the legal text and reviewed by a compliance person. **Open.**
- [ ] Legal text verification of all *verify* items. **Open.**

## 11. Applied in qla.2 (draft, pending compliance review)

- Mechanism: `nil` clause per framework already hides a control on that framework's tab.
- Only change: `supply_chain_docs` has no DORA mapping (`nil`). No DORA third-party evidence exists.
- All other controls keep all three frameworks. Their clauses are NIS2 or DORA articles that the evidence does speak to, so tabs differ little.
- Real differentiation needs manual gap rows (§8, bead `qla.3`), e.g. DORA Art. 28–30 register, Art. 24–27 testing, NIS2 Art. 23 reporting. Gap rows change the overall score, so the scoring rule for manual rows needs a decision first.
