# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Outage alerts for owners:** the rules "Domain Down" and "Domain Recovered" now send. The project manager and product owner are told at once, and the company and brand managers after 30 minutes if nobody acknowledges the outage. A site that goes down again within 15 minutes is announced later, if it stays down.
- **Leaked credentials** found by a breach lookup are sent through their rule when more accounts leaked than before. The lookup is started by hand.
- The uptime page of a domain shows who is alerted and who is next. "Who Gets Alerts" shows the same for every rule, and which domains have no uptime check.

### Changed

- **These three rules are switched off after the upgrade:** check "Who Gets Alerts" and enable them. Uptime policies keep working and do not repeat a message that a rule has just sent to the same address.

### Fixed

- Save buttons on the notification, delivery, API token and uptime pages, and headings on the start page, were hard to read because text and background had nearly the same colour.

## [0.46.0] - 2026-12-27

### Added

- **What runs here?** The domain page has one form for what people know: name the application, write down what you were told, who said it and whether it is assumed or confirmed. The application is created on the domain and in its project; a note alone is enough when nobody knows the application. Application pages show the same notes.
- **Contractors:** an application names the company that maintains it, separately from the company and brand that own it. Name the company in "What runs here?" or on the application form; a name that is not in the directory is added as a contractor. Organization pages list what each company maintains.
- **Discovery** under Ownership shows how much is known about each domain and the next question to ask, grouped by the person or company to ask. It can be narrowed to one step or one owning company.
- **Clues:** a domain without an application lists domains that may belong to the same one, with the reason: a redirect, a DNS alias, a shared certificate, the www address, the same built script file or, as a weak clue, the same server address. One click links the application as an assumption.
- **Answers from the source:** the person named as the source of an assumption can confirm it or say it is not true, on the Discovery page and without editor rights. A denied assumption becomes an open question again.
- **Answer by link:** an editor can create a link for one assumption and send it to somebody without an account, such as a contractor. The page shows the domain and the note and takes yes, no or a comment. A link works once, for 14 days, can be withdrawn, and only a hash of it is stored. Answers given this way are marked "by link", because the link is their only proof.
- **Collect clues** on the Discovery page queues light checks for the listed domains that have no application and no check in the last 7 days: DNS records, one visit to the site and its certificate. It is not a vulnerability scan and does not look for subdomains.
- **Connections** under System lists every outside service (e-mail, text messages, team chat, tickets, code repositories) with its state and the result of the last test. A wizard connects one in four steps: choose, details with a guide to the right token, a live test, save. A saved token is never sent to a changed address without being entered again.
- **Forgotten DNS aliases:** the light scan reports a domain or subdomain whose alias (CNAME) leads to something that is gone, under "TLS, Headers & Mail". It is high when somebody else may be able to take the target over: a deleted Azure or Elastic Beanstalk address, a missing S3 bucket or an unregistered domain. GitHub Pages and Heroku are medium, and any other missing name is low. A failed lookup is shown as not checked. Severity counts on domain pages can rise.
- **Forgotten DNS aliases of retired domains:** archived domains, placeholders and redirects, which security scans leave out, get this one DNS check every week, and every day while a problem is open. Problems are on the domain page and in one list on the Security tab of the dashboard. The first check of a domain never sends a notification.
- **Finding history:** each scan records when a problem of a domain or repository was first seen, when it disappeared and whether it came back. The security report shows "First seen" or "Came back", and the API and MCP return `first_seen_at` and `returned_at`. History starts with this release.
- **Mail spoofing checks:** the light scan reports missing or permissive SPF and DMARC on apex domains, under "TLS, Headers & Mail". Severity counts on domain pages can rise.
- **security.txt:** an apex domain whose site answers and publishes none gets an info finding.
- Two checks on the Technical evidence page for the above. Neither affects the risk score.

### Changed

- **New applications start as "not known yet"** for type, criticality and code custody, in the interface, API and MCP, where they used to start as website, operational and internal. Existing applications are unchanged, so their old defaults still look like facts.
- The documentation check on the Technical evidence page leaves applications with unknown code custody out and says how many there are. It includes applications maintained by a contractor or partner.
- **Notification routing rules now send.** Secrets, critical and high dependency vulnerabilities, expiring certificates and new critical or high domain findings go to the owners and channels set on the routing page, once per new or returned problem. **These rules are switched off after the upgrade:** check "Who Gets Alerts" and enable them. Uptime and breach rules are marked as not active yet. Policy webhooks keep working.
- **Compliance Readiness is now Technical evidence.** The page says what was checked, what each check does not show and which areas Ravner does not check at all. The overall readiness percentage is gone, and results read "No issues found", "Attention", "Problem" or "Not checked" in place of pass and fail. The audit pack export follows.

### Fixed

- SMS credentials saved in the interface are used. Before, the page said saved while only the server configuration counted. **Check them before you upgrade:** a complete set saved earlier takes effect now.
- Login and uptime e-mails use the sender address saved in the interface, like all other messages. Without one, all messages use the address set on the server.
- The SMTP account set on the server is no longer sent to a different mail server entered in the interface.
- A failed Teams, Slack or Discord message no longer writes the secret webhook address to the log, and logged form parameters hide tokens and keys.
- Links for invitations, sign-in, password reset and e-mail confirmation no longer appear in the request log. Such a link works until it is used or expires, so anybody who could read the log could use it.
- The domain's technical overview showed "None" for applications linked under Ownership & governance.
- The application page has its Repositories tab back. The view was reachable only from the repository list.
- Asset triage listed only the first 25 domains, so unassigned domains further down the alphabet never appeared.
- Quick edit of an application replaced values missing from its lists, such as Tier 2 criticality or hybrid custody, on save.
- A fully classified inventory reported "not assessed"; it now reports no issues.
- The certificate check reported a clean result with no certificate to check.
- The SSO check counts only when SSO is required for all users, not merely enabled.
- Assigning a domain to a project through the API or MCP now sets the project's company and brand, as the interface does.

### Security

- **ash** 3.43.0 and **ash_json_api** 1.9.0, for CVE-2026-147785 and CVE-2026-154051.

### Deployment notes

- Runs new database migrations. No new environment variables.
- **Routing rules for secrets, vulnerabilities, certificates and domain findings are switched off after the upgrade.** Check "Who Gets Alerts" and enable them.
- SMS credentials and a sender address saved earlier in the interface take effect now. Check them on System, Connections.
- The first night checks the DNS aliases of archived domains, placeholders and redirects without sending notifications. Look at the Security tab of the dashboard the next day.

## [0.45.0] - 2026-12-26

### Fixed

- Security report: every finding is on exactly one tab. Scanner results no other tab claimed, such as nuclei ones, are under CVEs & Vulnerabilities.
- Severity counts on the report follow the search box, and low and info findings are counted on the report and domain pages.
- A CVE reported both by a domain check and a repository scan under different identifiers is listed once when the advisory names them as aliases.

### Added

- **Scan results in the API and MCP:** `GET /api/v1/domains/:id/security` and the MCP tool `get_domain_security` return a domain's findings, severity counts, stored risk score, scan completeness and unassigned project repositories. Probe evidence, header values and secret values are not included.
- Note for operators: a token allowed `GET /api/v1/domains*`, or allowed to call `/mcp`, can now read these findings, including the file and line of a detected secret.

### Deployment notes

- No database migrations and no new configuration.
- Review existing API and MCP tokens: those allowed `GET /api/v1/domains*` or `/mcp` can now read security findings.
- Severity counts on domain pages can rise, as info findings are now counted.

## [0.44.0] - 2026-12-25

### Security

- **Elixir** 1.18.6 in the release image and 1.19.7 for development and CI, for CVE-2026-115274 and CVE-2026-109821.
- **plug** 1.21.0, for EEF-CVE-2026-155471.

### Changed

- **VCS tokens** are stored encrypted only when `RAVNER_ENCRYPTION_KEY` is set. Admin settings list every stored token, warn about plaintext, and can encrypt it (removing the plaintext) or replace it. Losing the key means issuing new tokens. Versions before 0.43.0 cannot read encrypted-only tokens.

- **Project repositories not assigned to a domain or application** are no longer counted on every domain of the project. The domain page and security report list them instead, with their vulnerability and secret counts and a link to the details. Portfolio, compliance and project totals still include them, once.
- **Risk scores** of domains that only had such findings will improve, or show as not measured, at their next recalculation. Nothing was fixed by this; the findings are now shown on the project. A project with several domains no longer counts them once per domain.

### Added

- **Token backfill for release environments:** `Ravner.Release.backfill_tokens/0` encrypts existing VCS tokens from `bin/ravner eval`. It creates the data key when none exists, refuses (and does not replace) a stored key that does not unwrap with the current `RAVNER_ENCRYPTION_KEY`, and is re-runnable.

### Fixed

- **Findings of incomplete scans** were hidden when an older scan had completed the same check: a partial run that found an exposed file showed nothing. They are now added to the earlier results.
- **TLS and header audit** of an unreachable target was recorded as successful and could clear earlier findings. It is now reported as failed or partial.
- **Dark web check** treated a `404` or a response without compromise counts as "no records". Both are now errors.
- **Editing a VCS integration** never saved the new token: the old one stayed in use although the page reported success. Tokens rotated this way should be entered again.
- **Scan retention** no longer deletes a scan whose phase result is still displayed, so findings do not disappear without a fix.
- **CVE tab** of the security report lists OSV.dev findings that have no CVE or GHSA id in the title.
- **Token encryption:** a stored data key that cannot be unwrapped is reported as `unwrap_failed` instead of being treated as missing, so a key change no longer creates a second data key silently.

### Deployment notes

- **No database migrations.**
- **Rescan** important domains: earlier "clean" TLS, header and dark web results may have come from checks that never ran.
- **Enter rotated VCS tokens again** if they were changed by editing an integration.
- **Encryption** stays optional. With `RAVNER_ENCRYPTION_KEY` set, encrypt existing tokens in Admin settings and keep a copy of the key.

## [0.43.0] - 2026-12-20

### Security

- **Scanner targets:** private, loopback and metadata addresses are refused before any scanner tool runs. HTTP probes, fingerprinting and redirect hops are pinned to the address that was checked, and redirects leaving the scanned site are not followed.
- **Webhooks** refuse private targets by default and do not follow redirects.
- **Authentication fails closed** for API, MCP and metrics requests without a valid token.
- **OIDC** binds a login to issuer and subject and requires a verified email.
- **Masquerade** requires a fresh sign-in, and its start and stop are recorded. Changes made while masquerading are attributed to the real admin.
- **Bulk delete** goes through the admin-only destroy policy.
- **Telemetry** is admin-only.
- **Scanner processes** no longer inherit the application environment (database URL, secrets, tokens).
- **Tool and response output** is capped; evidence snippets redact credentials; discovered hostnames, scan targets and GitLab base URLs are validated.
- **Token encryption at rest:** VCS tokens can be stored encrypted with a data key wrapped by `RAVNER_ENCRYPTION_KEY`. Without the key nothing changes. Tokens are still stored in plaintext until a later release.

### Added

- **SSO enforcement:** OIDC sign-in (Microsoft Entra ID, Google Workspace and other OIDC providers) is optional and can be enforced globally, per role or per user. A break-glass local admin is always exempt.
- **System status** shows the token encryption state.

### Changed

- **Compliance** reports "not assessed" instead of "pass" when no scans exist. Secret leakage passes only when the whole repository population was scanned.
- **Risk score** is computed from canonical findings. SCA and secrets are measured separately. Unmeasured dimensions are shown as unmeasured, not clean.
- **Accepted risk** is a label; accepted findings still count toward exposure.
- **Portfolio, compliance, executive and stats** read one findings set, and a shared repository's findings are counted once.
- **Repository scans** run off the LiveView process; open security views are notified after any repository scan.
- **One live security scan per domain**, announced on start.

### Fixed

- **Security card** shows newer failed scans and never calls partial or failed checks clean.
- **Failed or partial phases** are recorded as errors, not as clean.
- **HTTP probe** failures are phase errors.
- **Partial vulnerability lookups** are partial, not complete. A partial SCA run keeps earlier results instead of deleting them.
- **Report** never shows an unscanned or failed state as clean.
- **Dashboard** critical-threat tile never reads loading or failed as "no threats"; critical repository findings render without a timestamp.
- **Landing pulse** reflects current state, not scan history.
- **Domain list** single-row delete works.
- **Repository 404** on a file counts as absent only if the repository is reachable.
- **Compliance** counts findings of orphan repositories in vulnerability totals.
- **Project fallback domains** are recalculated when repositories change.
- **Secrets** that were not found stay resolved only when the scan covered them.

### Deployment notes

- **Migrations** (run in order): `secrets_scanned_at`, OIDC identity on users, masquerade sessions, SSO enforcement, `impersonated_by` on version tables, `ports_scanned_at`, `secrets_scan_complete`, encrypted token storage.
- **Secret leakage** is "not assessed" for existing repositories until they are scanned again (`secrets_scan_complete` defaults to false).
- **Encryption** is optional. To enable it, set `RAVNER_ENCRYPTION_KEY` (32 random bytes, base64) and run `mix ravner.crypto.backfill`. The system status page shows progress.
- **Private scan targets** are now refused. Scans of internal hosts will fail with a clear message.

## [0.42.0] - 2026-12-18

### Changed

- **Repository scans** run in the background. Scan and sync buttons show progress and are disabled while running; the card refreshes on completion.
- **Surface findings** are merged per check across recent scans. A later scan that skipped or failed a check keeps that check's earlier measured results.
- **Security posture card** shows combined surface and repository findings, the time and mode (light or heavy) of the scan behind each check, and severity counts as compact chips.
- **Cyber risk** section: executive heading, two-column metric grid with compact values.

### Fixed

- Repository findings no longer look removed after a surface scan.
- Risk metric labels stay inside their tiles on mid-width screens.



### Added

- **Assessment pipeline**: repository scans parse lockfiles (npm, pnpm, yarn, Go, Cargo, Composer, Python, Maven, Hex), record coverage and supply checks, and attach a policy decision per finding (ALLOW / REVIEW / BLOCK) with matched rule and reasons.
- **Threat intelligence**: CISA KEV and EPSS cached with daily refresh; KEV due dates stored per finding and exported.
- **Compliance controls**: `sbom_coverage`, `kev_remediation`, `license_compliance`, `iac_hygiene` (16 controls in total). Audit pack gains a Risk Exceptions section.
- **IaC discovery**: GitHub Actions workflows and Bitbucket Pipelines (`bitbucket-pipelines.yml`) audited for unpinned images and pipes.
- **Licence check**: SPDX classifier and optional npm registry lookup (`:npm_license_registry`, on by default, off in tests).
- **Notifications**: alerts for known-exploited and policy-blocked repository findings.

## [0.41.0] - 2026-12-18

### Added

- **Assessment pipeline**: repository scans parse lockfiles (npm, pnpm, yarn, Go, Cargo, Composer, Python, Maven, Hex), record coverage and supply checks, and attach a policy decision per finding (ALLOW / REVIEW / BLOCK) with matched rule and reasons.
- **Threat intelligence**: CISA KEV and EPSS cached with daily refresh; KEV due dates stored per finding and exported.
- **Compliance controls**: `sbom_coverage`, `kev_remediation`, `license_compliance`, `iac_hygiene` (16 controls in total). Audit pack gains a Risk Exceptions section.
- **IaC discovery**: GitHub Actions workflows and Bitbucket Pipelines (`bitbucket-pipelines.yml`) audited for unpinned images and pipes.
- **Licence check**: SPDX classifier and optional npm registry lookup (`:npm_license_registry`, on by default, off in tests).
- **Notifications**: alerts for known-exploited and policy-blocked repository findings.

## [0.40.0] - 2026-12-16

### Added

- **Design system**: `RavnerWeb.DS` component library (atoms, molecules, organisms) with shared section shell, donut, stacked bar, bar, trend chart, filter chip, checkbox, card, status badge, toggle, button, breadcrumb, page header, metric and empty block. Catalogue preview lives in Settings.
- **Theme**: three-way switch Royal / Dark / Light, Royal default. Palette tokens, DM Sans / DM Serif / DM Mono fonts and a type scale.
- **Navigation**: contextual sidebar per thematic section; page footer with role-gated navigation and version; footer status bar with quick-view counts and an activity log (toggle with backtick, close with Escape).
- **Domains**: quick views (Needs attention, SSL expiring, Unreachable, No brand) with counts; search inside brand, organization and project filters; popover dismissal on outside click and Escape.
- **Home**: 30-day portfolio risk trend for users with full portfolio access.
- **Admin**: Settings split into People & access, System and Docs groups.

### Changed

- Signed-in screens (domains, ownership, admin, uptime, dashboard, auth, modals) moved onto design tokens and components. Uppercase labels, hard boxes and inline styles removed.
- Project landscape renders with the TopologyGraph hook instead of Mermaid.
- Content Security Policy no longer allows unpkg.com.
- Compliance: NIS2 and DORA clause mappings corrected; DORA tab no longer lists supply-chain documentation control.
- Ownership tab navigation keeps a stable header height.

### Removed

- Lonkero scanner (licensed, distributed from a private repository). `security_scanner` accepts only `nuclei`; stored legacy values fall back to Nuclei.

## [0.39.0] - 2026-12-15

### Added

- **Regulatory scope on Compliance Readiness**: Administrators record whether the organization is legally subject to ISO 27001:2022, NIS2 and DORA, with the legal basis (for example Essential or Important entity under NIS2, financial entity under DORA Art. 2) and a free-text note. Frameworks marked "not in scope" are excluded from scores and show the recorded basis instead of an empty table. Frameworks that have not been assessed stay included. Editors can view the scope but cannot change it. The Markdown audit pack includes a Regulatory Scope section.

### Fixed

- **One-time login links**: Opening a one-time login link no longer uses it up. The link now opens a confirmation page and the token is consumed only when the user presses "Log in". Link previews, chat unfurlers and mail scanners previously consumed the link, so the recipient saw "invalid or expired". Links already issued keep working.
- **Compliance test coverage**: The compliance evaluator tests passed a keyword list to `evaluate/1`, which silently returned all controls. They now pass the framework name.

## [0.38.2] - 2026-12-12

### Changed

- **License**: Ravner is now released under the MIT license (`LICENSE`). Until now the repository had no license, which meant all rights reserved.

### Security

- **OIDC ID token signature verification**: `Ravner.Accounts.OidcClient` now verifies the ID token signature against the provider's JWKS (`jwks_uri` from discovery) before trusting any claim. Only `RS256` and `ES256` are accepted, so `alg: none` and HMAC tokens are rejected. Tokens with several audiences must carry `azp` equal to the client id. Previously only the payload was decoded and its claims checked.

## [0.38.1] - 2026-12-10

### Security

- Updated Phoenix to 1.8.18, Phoenix LiveView to 1.1.35, and Ash to 3.40.1 to address the reported security advisories. Also refreshed compatible `plug` and `spark` patch releases.

## [0.38.0] - 2026-12-10

### Improved

- **Personalized Operational Home**: Rebuilt the authenticated `/` page as a scoped portfolio brief with an actionable queue for outages, certificate renewals, critical security findings, owner gaps, and domain drift; added portfolio performance metrics, recent incidents, and direct links to the relevant workspaces.
- **Sharp Synergy Dashboard Surfaces**: Removed rounded corners from the `/dashboard` attention cards and aligned the home cockpit with the Synergy hairline, editorial layout.
- **Consistent Portfolio Scoping**: Applied assigned domain, project, and technical-owner scope across home and dashboard metrics, applications, monitors, security findings, drift, and triage summaries.
- **Signal Quality**: Limited the home security count to critical/high findings and retained the opt-in under-investigation filter with placeholder and retired assets excluded by default.

## [0.37.0] - 2026-12-10

### Added

- **Authenticated Portfolio Home**: Reworked `/` into an operational overview with domain health, uptime, HTTP, SSL, security and accessibility signals, plus active application counts, criticality mix, and missing technical-owner context.
- **Lifecycle Scope Control**: Added an unchecked-by-default `Include under investigation` option on the home page and `/dashboard`. Placeholder and retired domains, along with planned and retired applications, stay out of operational metrics; enabling the option includes `under_review` assets consistently.

### Improved

- **Dashboard Analysis Scope**: Kept `/dashboard` focused on its detailed analysis tabs and existing attention cards, while making its domain, application, uptime, drift, security, and chart data follow the selected lifecycle scope.
- **Cohort-Correct Reporting**: Removed the historical composite-risk chart from the dashboard because its snapshots cannot be recalculated for the selected lifecycle cohort.

## [0.36.0] - 2026-12-08

### Fixed & Improved

- **Security Scanning Consistency, Deduplication & Single Source of Truth (ADR 0026)**:
  - Decoupled domain surface scans (`security_scans`: `light_scan`, `security_scan`, `naabu`, `nuclei`, `breach_lookup`) from repository tables (`project_repository_vulnerabilities`, `project_repository_secrets`) so repository scans never overwrite or erase domain TLS/Header/Port/Exposure findings.
  - Added canonical `Ravner.SecurityScans.unified_findings_for_domain/1` combining surface scans, breach lookups, and live resolved repository vulnerabilities/secrets with deterministic CVE deduplication (`repo_sca` lockfile findings supersede duplicate passive `osv.dev` CVEs) and wired `SecurityScans.severity_counts_for_domain/1` + `SecurityReport` to this single source of truth.
  - Fixed `SecretsScanner` to auto-resolve previously active secrets removed from code on rescan (preserving `false_positive`), prevented pattern+entropy double matches on the same line, and classified `repo_secrets` under `Exposures` (`Repo Secret`) in `SecurityReport`.
  - Tagged distro-mapped passive CVEs (`Debian`, `Bitnami`) in `CveLookup` with `confidence: "low"` and a backport advisory note, and propagated OSV lookup failures instead of silently returning `{:ok, []}`.

## [0.35.0] - 2026-12-08

### Added

- **Enterprise MCP API Token Authentication & Expanded Governance Tools (ADR 0025)**:
  - Integrated `Ravner.Accounts.ApiToken` (`verify_api_token/1`, `allowed_ips` CIDR perimeter, `allowed_paths` scoping, expiry, immediate revocation, and least-privilege role actor propagation) into `RavnerWeb.Plugs.RequireMcpAuth` so top-level admins can mint read-only MCP keys from `/admin/api-tokens` without configuring `RAVNER_MCP_API_KEY` in ENV.
  - Added a 1-click **"Claude / MCP (Read-Only)"** preset (`#btn-preset-claude-mcp`) in `/admin/api-tokens` pre-filling `:viewer` + `POST /mcp` / `GET /mcp`, plus a copyable `claude mcp add --transport http ...` snippet inside the one-time secret modal.
  - Expanded read-only MCP tool catalog: added `list_applications`, `get_application`, and `technical_owner_id` on `list_project_repositories` in `Ravner.Inventory.AshDomain`, and enabled `AshAi` with `list_risk_exceptions` / `get_risk_exception` on `Ravner.Governance.AshDomain`.

## [0.34.0] - 2026-12-08

### Improved

- **Governance & Ownership UX Overhaul and Compliance Drill-Down (ADR 0024)**:
  - **Unified Governance Navigation & Shared Ownership Tabs**: Exposed `Compliance Readiness`, `Risk Exceptions`, `Renewal Calendar`, and `Executive Report` inside the top-bar `Governance` dropdown for `:admin` and `:editor` roles, and extracted a shared `RavnerWeb.Components.OwnershipNav.ownership_tabs/1` used consistently across `/ownership`, `/ownership/delivery`, and `/ownership/landscape`.
  - **Collapsible Onboarding Banners**: Wrapped static explanation cards on `/ownership`, `/ownership/delivery`, and `/ownership/projects/:id` in native `<details>` toggles (collapsed by default when records exist) while keeping actionable gap warnings prominent.
  - **Digital Landscape Governance Filters & Compact Table**: Replaced the 10-button type strip with a compact `<select>`, added `Missing Owner`, `Agency Code`, and `Undocumented` quick-filters, added search clear (`X`), and added a **Cards / Table** view switcher on `/ownership/landscape`.
  - **ApplicationShow UX Polish**: Made the 9-tab strip horizontally scrollable, surfaced a `Readiness Gaps` attention banner directly on `Overview` + gap count badge on `Topology Map`, and unified the header around a primary `Edit Application` CTA.
  - **Ownership Overview Gap Filter**: Added an `Only with gaps` toggle (`#ownership-gaps-toggle`) on `/ownership`.
  - **Compliance Readiness Inline Drill-Down**: Extended `Ravner.Governance.ComplianceEvaluator` with bounded offending asset lists (`items`) and added expandable `Details (N)` sub-rows on `/admin/compliance` with 1-click `Open` and `Accept Risk` actions.

## [0.33.1] - 2026-12-08

### Improved

- **Domains Listing UX & Detected Technologies Overhaul**:
  - Added detected technology pills (top 4 + `+N` overflow) directly inside each domain row (`RavnerWeb.DomainLive.IndexRow`) with match highlighting and 1-click click-to-filter.
  - Added missing technology chips (`[data-tech-chip]`) and scope chips (`Monitored`, `+ Archived`, `No placeholders`) to the `Active:` filter bar (`#active-filters-bar`) and fixed `filters_changed?/2` to clear bulk selection when technology/scope filters change.
  - Overhauled the `Technologies` sidebar facet (`RavnerWeb.DomainLive.IndexSidebar`): default popularity-descending sort (`Top` / `A-Z` toggle), instant local search (`#tech-facet-search`), collapsed-parent active version count badge (`1v`), and mutual exclusivity between base technology and specific version filters.
  - Deduplicated the `Subdomains` toggle (single source of truth in sidebar `Scope` group), separated `Show empty` into the `Filters` header, labeled Lighthouse scores (`LH <score>`), and limited row expandability/chevrons strictly to domains that actually have subdomains.

## [0.33.0] - 2026-12-07

### Added

- **Evidence-Based Compliance Readiness View (ISO 27001:2022 / NIS2 / DORA, ADR 0023)**:
  - Added pure-Ecto `Ravner.Governance.ComplianceEvaluator` (`evaluate/1`, `to_markdown/1`) computing 12 live, evidence-backed controls directly from Ravner's inventory, ownership, SSL/TLS, security, repository, uptime, alerting, SSO, risk-exception, and drift telemetry.
  - Added `/admin/compliance` (`RavnerWeb.AdminLive.Compliance` inside `<Layouts.admin_shell>`, behind `:require_editor`) with framework tabs (`All / ISO 27001:2022 / NIS2 / DORA`), status filters (`All / Failing / Partial / Passing`), readiness progress bar, Audit Pack Markdown export, and Print/PDF support.
  - Added `Compliance Readiness` link under the Governance & Reports section of the admin sidebar.
- **1-Click Remediation Actions**:
  - Wired inline **Accept Risk** (pre-filling `/admin/risk-exceptions` via query params) and **Create JIRA/GITHUB Ticket** (with deduplicated external ticket badges via `IssueTracker`) directly inside the `Readiness Gaps` panel on `ApplicationShow`.
  - Added `handle_params/3` query-parameter prefill (`target_type`, `target_id`, `finding_ref`, `title`) to `/admin/risk-exceptions`.
  - Added a dedicated **Weekly Executive Digest** toggle card (`#weekly-digest-card`) on `/admin/settings/notifications`.

## [0.32.0] - 2026-12-07

### Added

- **Enterprise OIDC Single Sign-On (Entra ID / Google Workspace / Okta, ADR 0022)**:
  - Added AES-256-GCM encrypted OIDC configuration (`oidc_status/0`, `save_oidc_settings/1`, `clear_oidc_secret/0`) in `Ravner.DeliverySettings` and `/admin/settings/sso` (`RavnerWeb.AdminLive.SsoSettings` inside `<Layouts.admin_shell>`) with copyable Redirect URI and live **Test Discovery**.
  - Added pure-`:req`/`:crypto` `Ravner.Accounts.OidcClient` (Discovery, PKCE S256, `state`/`nonce`, ID token claim validation, email domain allowlist, optional auto-provisioning + `DirectorySync` `Person` linking) and `RavnerWeb.OidcAuthController` (`/auth/oidc/login`, `/auth/oidc/callback`).
  - Added dynamic **"Sign in with <Provider>"** button to `/users/log-in` while preserving local password break-glass login.
- **Jira & GitHub Issues Integration**:
  - Added encrypted Jira & GitHub Issues settings in `DeliverySettings` + `/admin/settings/ticketing` (`RavnerWeb.AdminLive.TicketingSettings`).
  - Added pure-Ecto `external_tickets` (`Ravner.Integrations.ExternalTicket`) and `Ravner.Integrations.IssueTracker` (`create_ticket/3` via `:req` with deduplication).
- **Continuous Drift Detection (IP / Hosting / Shadow IT)**:
  - Added pure-Ecto `domain_drift_events` (`Ravner.Domains.DriftEvent`) and `Ravner.Domains.DriftDetector`, hooked automatically into `Domains.upsert_domain_metadata/3`.
  - Added the **Unacknowledged Infrastructure & Shadow-IT Drift** panel (`#dashboard-drift-events`) with 1-click **Acknowledge** on `/dashboard`.

## [0.31.0] - 2026-12-07

### Added

- **Auditable Risk Acceptance Governance (`Ravner.Governance.RiskException`, ADR 0021)**:
  - Added `Ravner.Governance.AshDomain`, `Ravner.Governance.RiskException` (`AshPaperTrail` + `VersionActor` + `Ash.Policy.Authorizer` with `:create`, `:revoke`, `:renew`, `:expire` actions), and `Ravner.Governance.RiskExceptions`.
  - Added `/admin/risk-exceptions` (`RavnerWeb.AdminLive.RiskExceptions` behind `:require_editor`, inside `<Layouts.admin_shell>`) and integrated active risk exceptions into `/admin/renewals` (`kind: :risk_exception`).
- **Historical Portfolio Risk Snapshots & 30-Day Trend Chart**:
  - Added pure-Ecto `portfolio_risk_snapshots`, `Ravner.Governance.RiskSnapshots` (`capture_snapshot/1`, `list_recent_snapshots/1`, `compute_composite_risk_score/1`, `score_delta/1`), and daily Oban Cron worker `Ravner.Workers.PortfolioRiskSnapshotWorker`.
  - Added the **30-Day Composite Risk Trend** panel (`#dashboard-risk-trend`) with delta badges to `/dashboard`.
- **Weekly Executive Digest & Printable Readiness Report (`/admin/reports/executive`)**:
  - Added `Ravner.Governance.ExecutiveReport` (`build/0`, `to_markdown/1`), `Ravner.Workers.WeeklyExecutiveDigestWorker` (Oban Cron, guarded by `weekly_digest_enabled`), and `/admin/reports/executive` with Print/PDF styling, Markdown export, and manual digest trigger.

## [0.30.0] - 2026-12-07

### Added

- **Native ChatOps Owner `@mention` Tagging (ADR 0020)**:
  - Extended `Ravner.Notifications.AudienceResolver` and `Ravner.Notifications.Router` to collect and propagate deduplicated `teams_handles`, `slack_handles`, `telegram_handles`, and `owner_labels` from functional owners (`PM`, `PO`, `technical_owner`, `backup_contact`).
  - Upgraded `WebhookDispatcher` (Slack `<@ID>`/`@handle` context blocks & Microsoft Teams Adaptive Card `msteams.entities` `<at>handle</at>` mentions) and `TelegramDispatcher` (`@handle` HTML-escaped footer) with graceful fallback when handles are absent.
- **Unified Admin Triage (`/admin/domain-registrations` & `/admin/breach-findings`)**:
  - Wrapped both LiveViews in `<Layouts.admin_shell>` and added them to *Operations & System* in the Admin sidebar.
  - Added search, expiry status filters, *Include retired* toggle, and inline Ash-audited `Deprecate` / lifecycle controls to `/admin/domain-registrations`, plus search, status, and severity filters to `/admin/breach-findings`.
- **Unified Renewal Calendar (`/admin/renewals`)**:
  - Added `Ravner.Domains.Renewals` (`Domains.list_renewals/1`) and `RavnerWeb.AdminLive.Renewals` behind `:require_editor` combining Primary operational SSL certificates and WHOIS domain registrations chronologically with horizon (`Overdue`, `Next 30d/60d/90d`, `All`), type (`SSL`, `WHOIS`), search, KPI strip, and CSV export.

## [0.29.0] - 2026-12-07

### Added

- **Noise-Free SSL/TLS Certificate Triage (`/admin/certificates`, ADR 0019)**:
  - Rebuilt `RavnerWeb.AdminLive.Certificates` inside `<Layouts.admin_shell>` (and added it to the Admin sidebar under *Operations & System*) defaulting to **Primary (`Apex`, `www.*`, and `:priority`)** operational domains, with 1-click switching to **Subdomains** or **All**, plus an opt-in **Include deprecated / abandoned** toggle.
  - Added domain/issuer search, expiry status filters (`All`, `Attention (Expired / <= 14d)`, `Expired`, `<= 14d`, `<= 30d`, `Healthy`, supporting `?status=attention`), and context-aware `Scan Expired` / `Scan Expiring <= 30d` / `Export CSV`.
  - Added inline Ash-audited domain lifecycle controls per row (lifecycle dropdown + 1-click **Deprecate**) so noisy or retired domains can be silenced immediately.
- **Actionable Portfolio Dashboard (`/dashboard`)**:
  - Fixed `Domains.DashboardStats.get_ssl_stats/1` to aggregate strictly over operational Primary (`Apex`, `www.*`, `:priority`) domains, eliminating noise from retired domains and technical subdomains (`mx.*`, `mail.*`).
  - Added the top **Needs Attention** 4-card Action Center (`Active Outages`, `SSL Attention`, `Critical Threats`, `Unclassified Assets`), the **Critical Applications & Ownership Readiness** panel, and header quick-action links.
- **Architecture Documentation**:
  - Added `documentation/architecture/adr/0019-ssl-certificate-triage-and-actionable-dashboard.md`.

## [0.28.0] - 2026-12-07

### Added

- **Technical Ownership on Applications & Repositories (ADR 0018)**:
  - Added `technical_owner_id` and optional `backup_contact_id` to `applications` and `technical_owner_id` to `project_repositories` (`20261207193723_add_technical_owners_to_applications_and_repositories.exs`), referencing `people` (`Ravner.Inventory.Person`) with `AshPaperTrail` auditing.
  - Enriched `Ravner.Architecture.TopologyGraph` with `technical_owner` metadata and a `missing_technical_owner` readiness gap check.
  - Extended `Ravner.Notifications.AudienceResolver` to include repository/application `technical_owner` and `backup_contact` in functional notification recipients.
- **Full-Page Application Onboarding & Editing Workbench (`/ownership/applications/new`, `/ownership/applications/:id/edit`)**:
  - Added `RavnerWeb.OwnershipLive.ApplicationForm` behind `:require_editor` replacing the cramped creation modal in `OwnershipLive.Landscape` and `OwnershipLive.ProjectShow`.
  - Features a 2-column layout with 5 structured sections (*Identity & Classification* with interactive Criticality cards, *Ownership & Technical Contacts* with live email/Teams/Slack preview, *Infrastructure & Documentation*, *Code Repositories & Mounted Domains* with searchable pickers and inline new repository URL registration, and *Enterprise Architecture*) alongside a sticky **Governance Readiness & Summary** sidebar.
- **Technical Contacts UI on `ApplicationShow` & `ProjectShow`**:
  - Added the **Technical Contacts** strip and **Edit Application** workbench link to `OwnershipLive.ApplicationShow`.
  - Added repository **Maintainer** display on `ApplicationShow` and an inline 1-click **Technical Owner** selector per repository on `ProjectShow`.
- **Architecture Documentation**:
  - Added `documentation/architecture/adr/0018-application-onboarding-workbench-and-technical-owners.md`.

## [0.27.0] - 2026-12-07

### Added

- **Unified Admin Navigation Shell (`<Layouts.admin_shell>`, ADR 0017)**:
  - Reorganized the Admin panel around a persistent 4-section left sidebar (`#admin-sidebar`) covering **People & Access**, **Notifications & Delivery**, **Integrations & Keys**, and **Operations & System** with role-aware visibility (`:admin` vs `:editor`).
  - Simplified the top navbar Admin dropdown from 15 flat links into 4 clean category groups and wrapped all 13 `/admin/*` LiveViews in `<Layouts.admin_shell>`.
- **`Person` ChatOps Contact Fields & `User <-> Person` Directory Sync (`Ravner.Accounts.DirectorySync`)**:
  - Added `teams_handle`, `slack_handle`, and `telegram_handle` to `people` (`20261207183148_add_chatops_handles_to_people.exs`) and `Ravner.Inventory.Person` (Ash-audited via `AshPaperTrail`).
  - Added `Accounts.ensure_person_for_user/2`, `Accounts.auto_link_matching_people/1`, and `Accounts.user_scope_preview/1`.
- **Actionable Directory UX (`/admin/users`, `/admin/people`, `/admin/invites`)**:
  - Upgraded `/admin/users` with an **Ownership Profile & Scope** column (`Global access`, `N projects · M domains`, or `No linked profile — sees 0 assets` warning), 1-click **Create & Link Profile**, and header **Auto-link by Email**.
  - Upgraded `/admin/people` with **Contact & ChatOps** handle display/form inputs, `Active (<role>)` vs `Contact only` status, and 1-click **Invite to Ravner** prefilling `/admin/invites/new`.
- **Architecture Documentation**:
  - Added `documentation/architecture/adr/0017-admin-information-architecture-and-person-user-single-source-of-truth.md` and `documentation/architecture/admin-panel-and-directory.md`.

## [0.26.0] - 2026-12-07

### Added

- **Ash-Audited Bulk Ownership Classification APIs (ADR 0016)**:
  - Added `Ravner.Inventory.BulkClassification` (`Inventory.bulk_assign_projects/3`, `bulk_classify_applications/3`, `bulk_assign_repositories/3`, `triage_summary/0`) and `Domains.bulk_attach_application/3`, enforcing `Ash.Policy.Authorizer` and per-record `AshPaperTrail` + `VersionActor` audit trails.
- **Asset Triage & Bulk Classification Workbench (`/admin/triage`)**:
  - Added `RavnerWeb.AdminLive.AssetTriage` behind `:require_editor` (`:admin` and `:editor`) with live orphan counters across 4 asset tabs (**Domains**, **Projects**, **Applications**, **Repositories**), ReDoS-free wildcard pattern search (e.g. `*.brand.com`), *Unclassified Only / All* toggle, **Select All Filtered**, and contextual one-pass **Assign Selected** forms.
  - Added direct **Asset Triage** navigation links in the *Inventory* menu (`Layouts`) and `OwnershipLive.Index`.
- **Architecture Documentation**:
  - Added `documentation/architecture/adr/0016-asset-triage-workbench-and-bulk-ownership-classification.md` and `documentation/architecture/asset-triage-and-bulk-classification.md`.

### Changed

- **Line-Art Iconography Cleanup (Zero Emoji in UI)**:
  - Replaced remaining Unicode emoji across `DashboardLive.Index`, `AdminLive.UptimeNotifications`, and `Ravner.Architecture.MermaidSerializer` with crisp line-art Heroicons (`<.icon name="hero-..." />`) and plain text labels.

## [0.25.0] - 2026-12-07

### Added

- **Intermediate Infrastructure Governance (`Ravner.Inventory.InfrastructureNode`, ADR 0015)**:
  - Added `infrastructure_nodes` (`20261207152714_create_infrastructure_nodes.exs`) and `Ravner.Inventory.InfrastructureNode` Ash resource with `AshPaperTrail` + `VersionActor` + `Ash.Policy.Authorizer` covering Load Balancers, WAF/CDN, Reverse Proxies, VPN Gateways, Message Brokers, Cache Clusters, and Bastions.
  - Added `Inventory.list_infrastructure_nodes/1`, `get_infrastructure_node!/1`, `create_infrastructure_node/2`, `update_infrastructure_node/3`, and `delete_infrastructure_node/2`, plus the **Network & Infrastructure Nodes** section and `<.synergy_modal>` form on `OwnershipLive.ApplicationShow`.
- **Canonical 5-Layer Topology Graph Builder & Multi-Format Export**:
  - Added `Ravner.Architecture.TopologyGraph.build_for_application/1` assembling Governance (`Brand` → `Organization` → `Project` + PM/PO), Domains (`mount_path` + ingress routing through WAF/LB + live downtime), Infrastructure (`NetworkAccess`, `InfrastructureNode`, `HostingEnvironment`, `Datastore`), Repositories (live critical CVEs & active secrets), and Dependencies (`ApplicationDependency` + `ExternalService`), alongside automated **Readiness Gaps**.
  - Added `Ravner.Architecture.D2Serializer` for one-click **D2** diagram export and upgraded `Ravner.Architecture.MermaidSerializer.serialize_graph/1`.
- **Interactive Self-Hosted Topology Map (`Cytoscape.js` + `Dagre`, Zero Extra Containers)**:
  - Bundled `cytoscape` + `cytoscape-dagre` as a self-contained ESM vendor bundle (`assets/vendor/cytoscape-dagre.js`, built via Phoenix `esbuild` with zero Node.js/npm/container changes) and wired the `TopologyGraph` Phoenix LiveView hook (`assets/js/topology_graph.js`).
  - Added the lazy-loaded **Topology Map** tab on `OwnershipLive.ApplicationShow` (`/ownership/applications/:id?tab=topology`) with 5 layer toggles, `LR` / `TB` layout switching, pan/zoom/fit controls, clickable **Node Inspector** with **Blast Radius** highlighting, **Readiness Gaps** panel, and 1-click **D2 / Mermaid / PNG** export.
- **Critical Applications Focus in Landscape**:
  - Added the **Critical Only** (`mission_critical` + `tier_1`) quick filter and direct **Topology Map** links on application cards in `OwnershipLive.Landscape`.
- **Architecture Documentation**:
  - Added `documentation/architecture/adr/0015-interactive-application-topology-graph-and-infrastructure-nodes.md` and `documentation/architecture/application-topology-graph.md`.

## [0.24.0] - 2026-12-07

### Added

- **Encrypted Multi-Channel ChatOps Delivery & Telegram Dispatcher (ADR 0014)**:
  - Extended `Ravner.DeliverySettings` (AEAD AES-256-GCM) with encrypted global channel configuration for **Slack**, **Microsoft Teams**, **Discord**, and **Telegram** (`chatops_status/0`, `save_chatops_channel/2`, `clear_chatops_channel/1`, `get_plain_settings/0`). Secrets are write-only and never exposed in LiveView assigns or HTML.
  - Added `Ravner.Notifications.TelegramDispatcher` using `:req` (HTML formatting & escaping, bot token redacted from logs) and `Ravner.Notifications.send_test_channel/2`.
  - Added the **ChatOps** tab in `/admin/settings/delivery` (`AdminLive.DeliverySettings`) with masked write-only secret inputs, enable toggles, **Send Test**, and **Clear credentials**.
- **Configurable Notification Routing Rules (`NotificationRule` Ash Resource) & Dynamic Owner Resolution**:
  - Added `Ravner.Notifications.AshDomain` and `Ravner.Notifications.Rule` (`20261207132833_create_notification_rules.exs`) with `Ash.Policy.Authorizer`, `AshPaperTrail` + `VersionActor` audit history, explicit `:update`, `:toggle_enabled`, and `:reset_rule` actions, and 8 recommended low-noise defaults (`uptime_down`, `uptime_recovered`, `secret_leak`, `critical_cve`, `high_cve`, `ssl_expiry_urgent`, `ssl_expiry_warning`, `breach_finding`).
  - Added `Ravner.Notifications.AudienceResolver` dynamically mapping affected domains and projects to **Functional Owners** (PM/PO), **Business Owners** (Organization/Brand Managers), **Security Admins**, and enabled ChatOps channels, with two-stage business escalation support.
- **Unified Notification Router, Cooldowns, Delivery Logs & Admin Routing Matrix UI**:
  - Added pure-Ecto `notification_delivery_logs` (`20261207140522_create_notification_delivery_logs.exs`), `Ravner.Notifications.DeliveryLog`, `Ravner.Notifications.DeliveryLogs` (with cooldown window checks), `Ravner.Notifications.Router`, and `Ravner.Workers.NotificationDispatchWorker` on the `:notifications` Oban queue.
  - Added `/admin/settings/notifications` (`AdminLive.NotificationRules`) behind `:require_admin` with a **Routing Matrix** tab (per-event owner groups, channels, cooldowns, escalation delays, and **Reset to Recommended Defaults**) and a filterable **Delivery Log** tab.
- **Lightweight Incident Acknowledge for Escalation Control**:
  - Added `acknowledged_by_id` and `acknowledged_at` to `downtime_windows` (`20261207141357_add_acknowledge_to_downtime_windows.exs`), `Uptime.acknowledge_downtime_window/2`, and `Uptime.downtime_window_acknowledged?/1`.
  - Wired `NotificationDispatchWorker` to suppress delayed business-owner escalations when an incident has already been acknowledged or resolved, and added the **Acknowledge** action & status badge in `UptimeLive.Show`.
- **Architecture Documentation**:
  - Added `documentation/architecture/adr/0014-configurable-notification-routing-encrypted-channels-and-escalation-ack.md` and `documentation/architecture/notifications-and-routing.md`.

## [0.23.0] - 2026-12-07

### Added

- **Multi-App Domain Topology (`application_domains`, ADR 0013)**:
  - Added `application_domains` M:N join table (`20261207115109_create_application_domains.exs`, with `mount_path`, `role`, and automatic backfill from `domains.application_id`) and `Ravner.Inventory.ApplicationDomain` Ash resource.
  - Added `Inventory.link_application_domain/3`, `unlink_application_domain/3`, `list_domain_applications/1`, and `list_application_domains/1`, enabling multiple applications (e.g., Payload CMS `/`, Headless Magento `/shop`, Storelocator `/locator`) to mount on a single domain.
- **Internal Application Dependencies (`application_dependencies`)**:
  - Added `application_dependencies` M:N table (`20261207120546_create_application_dependencies.exs`, with `dependency_type`, `notes`, and `no_self_dependency` constraint) and `Ravner.Inventory.ApplicationDependency` Ash resource.
  - Added `Inventory.list_upstream_dependencies/1`, `list_downstream_dependencies/1`, `link_application_dependency/3`, and `unlink_application_dependency/2`, surfaced in the unified **Dependencies & Integrations** tab on `OwnershipLive.ApplicationShow` (*Depends On*, *Used By / Blast Radius*, and *External SaaS Services*).
- **Code Custody & Multi-Link Documentation Governance**:
  - Added `code_custody` (`internal`, `agency`, `vendor`, `unknown`), `custody_notes`, and `documentation_status` (`documented`, `partial`, `undocumented`) to `Ravner.Inventory.Application`, plus `application_documentation_links` (`20261207121503_add_custody_and_documentation_to_applications.exs`) and `Ravner.Inventory.ApplicationDocumentationLink` for Confluence/runbook/architecture links.
  - Added header custody/docs badges, Overview **Documentation & Reference Links** card, agency-aware empty state on the Repositories tab, and documentation/custody fields in `Edit Metadata`.
- **Domain-First Serving Applications Card & Repository Linking UX Polish**:
  - Added the **Serving Applications** card and `+ Attach Application` modal on `DomainLive.Show` (Governance tab), surfacing `mount_path`, `role`, custody/docs badges, clickable Confluence links, and upstream dependencies directly from the domain view.
  - Upgraded `ApplicationModals.link_repository_modal/1` with live search, same-project prioritization, and repository role selection (`primary`, `frontend`, `backend`, `infra`, `webcomponent`, `library`).
- **Architecture Documentation**:
  - Added `documentation/architecture/adr/0013-multi-app-domain-topology-dependencies-and-documentation-governance.md` and `documentation/architecture/application-topology-and-documentation.md`.

### Changed

- **Multi-App Repository & Risk Resolution**:
  - Updated `Inventory.resolve_repositories_for_domain/1` and `list_affected_domain_ids_for_repository/1` to traverse all applications mounted on a domain via `application_domains` (in addition to legacy `domains.application_id`), so `RepoScanner`, `SecretsScanner`, `DomainLive.SecurityReport`, and `RiskScore` automatically cover every application serving a domain.

## [0.22.0] - 2026-12-07

### Added

- **Canonical M:N `Application ↔ ProjectRepository` Wiring (ADR 0012)**:
  - Added `application_repositories` join table (`20261207111247_create_application_repositories.exs`, including automatic backfill from `project_repositories.application_id`) and `Ravner.Inventory.ApplicationRepository` Ash resource with `Ash.Policy.Authorizer`.
  - Added `many_to_many :repositories` on `Ravner.Inventory.Application` and `many_to_many :applications` on `Ravner.Inventory.ProjectRepository`, plus `Inventory.link_application_repository/3`, `unlink_application_repository/3`, `list_application_repositories/1`, and `list_affected_domain_ids_for_repository/1`.
  - Added canonical `Inventory.resolve_repositories_for_domain/1` and `resolve_repositories_for_domain_with_source/1` (`:application` → `:domain` → `:project` fallback, deduplicated by `repo.id`).
  - Added `documentation/architecture/adr/0012-canonical-repository-application-domain-wiring-and-scan-resolution.md` and `documentation/architecture/repository-application-wiring.md`.
- **Application Repository Management UI**:
  - Added a dedicated **Repositories** tab (`ApplicationShowTabs.repositories_tab/1`) and link modal (`ApplicationModals.link_repository_modal/1`) in `OwnershipLive.ApplicationShow`.
  - Displayed linked `Application` badges in `AdminLive.Repositories` and `Application Repo` provenance badges in `DomainLive.VcsPanel`.

### Changed

- **Unified Scanner, RiskScore & SecurityReport Resolution (Zero CVE Inflation)**:
  - Updated `RepoScanner.scan_domain_repositories/1`, `SecretsScanner`, and `Ravner.Governance.RiskScore` to resolve repositories via `Inventory.resolve_repositories_for_domain/1` and recalculate risk scores for all affected domains across shared Application repositories.
  - Updated `DomainLive.SecurityReport` to render live `project_repository_vulnerabilities` and active `project_repository_secrets` directly from resolved repositories without duplicating `scan_findings` per domain.
  - Updated `Inventory.list_project_repositories/1` (used by `SbomSerializer.generate_for_project/2`) to include repositories linked through a project's Applications, and stopped redundant writes to legacy `Domain.repository_url` when setting a primary repository.

## [0.21.0] - 2026-12-07

### Added

- **Complete Governance Audit Trail Actor Attribution (18/18 Resources)**:
  - Adopted `Ravner.Governance.VersionActor` across all 17 remaining `AshPaperTrail` governance resources (`UserResource`, `UserInviteResource`, `ApiToken`, `Domain`, `Brand`, `Organization`, `Project`, `Person`, `ProjectRole`, `Registrar`, `HostingEnvironment`, `NetworkAccess`, `ExternalService`, `ValueStream`, `BusinessCapability`, `Datastore`, `ArchitectureConstraint`) with migration `20261207073151_add_actor_id_to_remaining_governance_versions.exs` (`actor_id :bigint`, no FK).
  - Updated all `AshRunner.list_versions/3` callers to pass `load: [:actor]` and rendered `actor: {VersionActor.label(version)}` in `RavnerWeb.DomainComponents.governance_audit_trail/1` (Domain, Brand, Organization timelines), backed by expanded unit and integration tests.
- **ADR 0011 & Frontend Performance Architecture Guide**:
  - Added `documentation/architecture/adr/0011-frontend-responsiveness-live-navigation-and-async-loading.md` and `documentation/architecture/frontend-performance.md`.
  - Added `test/ravner_web/live/navigation_test.exs` regression coverage for LiveView `navigate=` transitions and active path highlighting.

### Changed

- **Frontend Responsiveness & Performance Overhaul (ADR 0011 P1–P4)**:
  - **P1 — LiveView SPA Navigation**: Moved the top navigation bar and `.ThemeToggle`/`.Dropdown` hooks from `root.html.heex` into `Layouts.app`, tracked `@current_path` in `UserAuth` (plug + router-mounted `handle_params` hook), switched all LiveView nav links to `navigate=` (keeping `href=` only for controller/external endpoints), and added `destroyed()` listener cleanup to `.Dropdown`.
  - **P2 — Non-Blocking Async Data & Lazy Tabs**: Switched `DashboardLive.Index` to parallel `assign_async/3` (`:dashboard`, `:security_summary`) with Synergy loading skeletons (`Tabs.loading_skeleton/1`), lazy-loaded `:uptime_summary` on first `"uptime"` tab activation, and eliminated redundant static-phase inventory queries in `DomainLive.Index`.
  - **P3 — Self-Hosted Fonts**: Replaced the render-blocking Google Fonts `@import` (10 variants) in `assets/css/app.css` with self-hosted Lato `.woff2` (`300`, `400`, `700` — `latin` + `latin-ext`, ~51 KB total) in `priv/static/fonts/` with `font-display: swap` and `<link rel="preload">` in `root.html.heex`.
  - **P4 — Instant JS Modal Dismiss & PubSub Coalescing**: Upgraded `synergy_modal/1` with `JS.hide` + `JS.push` for 0 ms client-side dismiss transitions across all 44 modals, and coalesced rapid PubSub scan broadcasts in `DomainLive.Index` (350 ms) and `DomainLive.Show` (250 ms).

## [0.20.0] - 2026-12-07

### Added

- **Synergy Atomic Design System & Live Showcase (ADR 0010)**:
  - Defined `@theme` tokens in `assets/css/app.css` (`--text-4xs`, `--text-3xs`, `--text-2xs`, `--synergy-*`) while preserving Ravner's existing minimalist hairline look and feel.
  - Added atomic component layers in `RavnerWeb.Components.Synergy.{Atoms,Molecules,Organisms}` (`synergy_badge/1`, `synergy_status_pill/1`, `synergy_card/1`, `synergy_modal/1`, `synergy_filter_bar/1`, etc.), auto-imported via `RavnerWeb.html_helpers/0`.
  - Added live interactive `/admin/design-system` component showcase (`AdminLive.DesignSystem` + `test/ravner_web/live/admin_live/design_system_test.exs`) and architecture documentation (`documentation/architecture/adr/0010-atomic-design-system-synergy-and-live-component-showcase.md`, `documentation/architecture/design-system.md`).
- **Governance Audit Trail Actor Attribution (`Ravner.Governance.VersionActor`)**:
  - Added `Ravner.Governance.VersionActor` mixin for `AshPaperTrail` resources storing `actor_id` without a foreign key so audit history survives user deletion, with `belongs_to :actor` and human-readable `label/1` formatting (loaded user, deleted `"User #id"`, virtual `"API / MCP service"`, `"System"`).
  - Wired `VersionActor` into `Ravner.Inventory.Application` (migration `20261206224520_add_actor_id_to_application_versions.exs`), `AshRunner.list_versions/3` (`load: [:actor]`), and `ApplicationShowTabs`, backed by unit and LiveView tests.

### Changed

- **Full UI Modularization & Synergy Adoption**:
  - Eliminated all 16 hand-rolled `fixed inset-0` modal overlays in favor of 44 `<.synergy_modal>` usages extracted into 11 dedicated modal component modules (`api_token_modals`, `application_modals`, `brand_modals`, `delivery_modals`, `domain_modals`, `invite_modals`, `landscape_modals`, `organization_modals`, `project_modals`, `repository_modals`, `user_modals`).
  - Replaced all 829 arbitrary `text-[*px]` micro-font classes under `lib/ravner_web` with Synergy typography tokens and standard Tailwind scale classes.
  - Adopted `<.synergy_filter_bar>` across 10 inventory and ownership views.
  - Modularized oversized HEEx templates into focused tab and modal components (`project_show`: 1,854 → 274 LOC, `application_show`: 1,514 → 289 LOC, `repositories`: 1,311 → 553 LOC, `dashboard_live/index`: 1,253 → 727 LOC) and migrated admin repositories and application audit trail to LiveView `stream/3`.

### Fixed

- **Bearer Session Token Whitespace Handling (`RavnerWeb.Plugs.RequireApiAuth`)**:
  - Preserved raw 32-byte binary session tokens containing leading/trailing whitespace bytes (`0x09..0x0D`, `0x20`) before falling back to `String.trim/1`, matching `RequireMcpAuth` and preventing ~5% random session token auth failures; added regression test in `test/ravner_web/api/json_api_test.exs`.

## [0.19.3] - 2026-12-06

### Added

- **Shared Governance Execution (`Ravner.Governance.AshRunner`)**:
  - Added `Ravner.Governance.AshRunner` (`system_actor/0`, `auth_opts/1`, `execute/6`, `list_versions/2`) and unit tests (`test/ravner/governance/ash_runner_test.exs`) to centralize Ash write execution, `:forbidden` mapping, changeset fallback, and audit version listing.
- **Pluggable Scanner Contract (`Ravner.Scans.VulnerabilityScanner`)**:
  - Introduced `@behaviour Ravner.Scans.VulnerabilityScanner` with `Ravner.Scans.Scanners.NucleiAdapter` (declarative `@tech_tag_rules`) and `Ravner.Scans.Scanners.LonkeroAdapter`, backed by unit tests (`test/ravner/scans/vulnerability_scanner_test.exs`).
- **Shared VCS & Error Utilities**:
  - Added `Ravner.Integrations.VCS.Http` for shared credential, timestamp, path resolution, and JSON error parsing across GitHub, GitLab, and Bitbucket adapters.
  - Added `Ravner.ChangesetErrors` (exported in `Ravner` Boundary, with unit tests in `test/ravner/changeset_errors_test.exs`) for safe changeset formatting without `String.to_existing_atom/1`.

### Changed

- **Eliminated All `authorize?: false` Policy Bypasses**:
  - Replaced all 71 `authorize?: false` calls across `Ravner.Inventory`, `Ravner.Domains`, and `Ravner.Accounts` with explicit `AshRunner.auth_opts/1` actor propagation so every governance read/preload evaluates `Ash.Policy.Authorizer`.
- **Modular Domain Decomposition Behind Stable `defdelegate` Facades**:
  - Decomposed `Ravner.Domains` (1,532 → 708 LOC) into `Ravner.Domains.Query` and `Ravner.Domains.BulkImport`.
  - Decomposed `Ravner.Inventory` (1,348 → 825 LOC) into `Ravner.Inventory.Repositories` and `Ravner.Inventory.Architecture`.
  - Decomposed `Ravner.Accounts` (1,153 → 867 LOC) into `Ravner.Accounts.Invites` and `Ravner.Accounts.ApiTokens`.
  - Decomposed `Ravner.Scans.SecurityRunner` (1,039 → 769 LOC) via `VulnerabilityScanner.adapter_for/1`.
- **Error Handling & Documentation Alignment**:
  - Narrowed 17 broad `rescue _ ->` blocks across `Inventory`, `Domains`, `Notifications`, and `PrometheusSerializer` to explicit exception classes.
  - Updated ADR 0009 and `documentation/architecture/domain-boundaries.md` to reflect Phase 2 backend completion (637 tests, 0 failures, 0 Credo/Dialyzer/Boundary issues).

## [0.19.2] - 2026-12-06

### Added

- **ADR 0009 & Architectural Governance Documentation**:
  - Added `documentation/architecture/adr/0009-dx-quality-gates-compile-time-boundaries-and-modular-consolidation.md` formalizing DX quality gates, explicit compile-time `Boundary` exports, Stop Line consolidation, and facade-based modular decomposition.

### Changed

- **Explicit `Ravner` Boundary Exports & Runtime Facades**:
  - Replaced `exports: :all` on `Ravner` with an explicit compile-time export list, encapsulating `Ravner.Workers.*`, `Ravner.Scans.SecurityRunner`, `Ravner.TaskSupervisor`, and `Ravner.ScanTaskSupervisor`.
  - Routed all 12 `RavnerWeb` LiveViews/components and `Ravner.Application` through domain facades (`Ravner.Scans`, `Ravner.SecurityScans`, `Ravner.A11y`, `Ravner.Lighthouse`, `Ravner.Integrations.VCS`, `Ravner.Admin.SystemOps`).
- **Stop Line Consolidation (`Accounts` & `Domains`)**:
  - Consolidated `Ravner.Accounts` invitations onto `Ravner.Accounts.UserInviteResource` (removed duplicate `UserInvite` Ecto schema and 2 redundant DB round-trips) and removed unused `UserTokenResource` Ash wrapper so auth session tokens (`UserToken`) stay on pure Ecto.
  - Documented the hybrid Ash read-projection / Ecto bulk-write pattern for `DomainMetadata`, `DnsRecord`, `TechEvidence`, and `DiscoveredUrl`.

### Security

- **Safe User-Param Allowlists**:
  - Replaced all 5 `String.to_existing_atom/1` calls on user-supplied params (`AdminLive.UptimeNotifications`, `AdminLive.DeliverySettings`, `AdminLive.Jobs`, `AdminLive.ApiTokens`, `DomainExportController`) with explicit allowlist maps and added 6 regression tests (628 tests, 0 failures).

## [0.19.1] - 2026-12-06

### Changed

- **Strict Credo Complexity, Nesting & Arity Enforcement (`15 / 3 / 8`)**:
  - Tightened `.credo.exs` thresholds to `CyclomaticComplexity: 15`, `Nesting: 3`, and `FunctionArity: 8`.
  - Decomposed 42 high-complexity or deeply nested functions across 27 modules in `lib/ravner/` and `lib/ravner_web/` into focused private helpers (net -80 LOC) with zero behavioral changes and full `mix precommit` verification (622 tests, 0 Credo issues, 0 Dialyzer errors, 0 Boundary violations).

## [0.19.0] - 2026-12-06

### Added

- **Unified Developer Experience, Static Analysis & CI Pipeline**:
  - Added `.credo.exs`, `.sobelow-conf`, `.dialyzer_ignore.exs`, `.tool-versions` (`erlang 28.3.2`, `elixir 1.19.3-otp-28`, `nodejs 24.13.0`), and `mix_audit` (`mix hex.audit` / `mix deps.audit`).
  - Added `Tidewave` MCP server (`:dev` only) mounted at `/tidewave/mcp` in `RavnerWeb.Endpoint`.
  - Extended `mix precommit` and `Taskfile.yml` to enforce the full 6-step quality gate: `compile --warnings-as-errors`, `format --check-formatted`, `credo`, `sobelow --config`, `test`, and `dialyzer`.
  - Added GitHub Actions CI workflow (`.github/workflows/ci.yml`) running all quality, security, dependency audit, ExUnit, and Dialyzer gates against PostgreSQL 16.
  - Added `Ash` and `Oban` packages to `.formatter.exs` `import_deps`.
- **Compile-Time Domain Boundaries (`Boundary`)**:
  - Enabled `:boundary` compiler tracer before `Mix.compilers()` to enforce architectural boundaries across `RavnerWeb`, `Ravner`, `Ravner.Repo`, `Ravner.SystemCommand`, `Ravner.Formatting`, `Ravner.ScanConfig`, `Ravner.DeliverySettings`, `Ravner.Mailer`, `Ravner.Application`, and `Ravner.Release`.
  - Extracted dedicated domain facades (`Ravner.Admin.SystemOps`, `Ravner.Accounts.DeliveryHierarchy`, `Ravner.Uptime.NotificationsAdmin`) so `RavnerWeb` is compiler-forbidden from accessing `Ravner.Repo` or `Ravner.SystemCommand` directly.
- **Fail-Closed Test Database Isolation**:
  - Restricted `.env` loading in `config/config.exs` to `:dev` only and updated `config/test.exs` to read `TEST_DATABASE_URL` with an explicit localhost guard (requiring `ALLOW_REMOTE_TEST_DB=1` for non-local hosts).

### Security

- **Patched All Hex Security Advisories**:
  - Upgraded vulnerable dependencies (`ash` 3.39.2, `ash_paper_trail` 0.8.1, `ash_postgres` 2.16.0, `phoenix` 1.8.17, `phoenix_live_view` 1.1.34, `bandit` 1.15.0, `plug` 1.20.4, `postgrex` 0.23.0, `req` 0.7.5, `req_llm` 1.32.0, `ex_aws` 2.8.3, `ex_aws_ses` 2.5.0, `swoosh` 1.31.0, `decimal` 3.2.0, `yaml_elixir` 2.13.0, `ymlr` 5.1.6); `mix hex.audit` and `mix deps.audit` report zero advisories.
  - Configured `config :ash, default_string_length_count: :codepoints` per Ash 3.39 security guidance.
- **DeliverySettings Authenticated Encryption (`AES-256-GCM`)**:
  - Replaced unauthenticated `:aes_256_ctr` with static zero IV in `Ravner.DeliverySettings` with versioned `RVN1` AES-256-GCM envelopes (12-byte random nonce, 16-byte authentication tag, AAD, domain-separated SHA-256 key) while retaining backward-compatible decryption for legacy CTR rows, backed by regression tests in `test/ravner/delivery_settings_test.exs`.
- **Web Hardening (Sobelow)**:
  - Added explicit `Content-Security-Policy` headers on `:browser` and `:admin_api_docs` pipelines and `:protect_from_forgery` on `:admin_api_docs` in `RavnerWeb.Router`.
  - Replaced raw `send_resp/3` with `Phoenix.Controller.send_download/3` in `RavnerWeb.SbomController`.

### Fixed

- **Static Type Safety (109 → 0 Dialyzer Warnings, 0 Ignores)**:
  - Fixed invalid `Ravner.ActivityLog.emit(:info, ...)` call in `Ravner.BreachFindingCtx.set_status/2` (changed to `:done` to prevent runtime `FunctionClauseError`).
  - Corrected `@type t` definitions on Ecto schemas (`SecurityScan`, `ScanFinding`, `BreachFinding`, `A11yScan`, `ApiKey`, `DeliverySettings.Setting`, `LighthouseScan`, `NotificationPolicy`, `NotificationGroup`, `NotificationRecipient`) and aligned context `@spec` contracts (`Scans.Http`, `Scans.CveCache`, `Domains`, `Inventory`).
  - Broke the `Ravner -> RavnerWeb.Endpoint` compile-time dependency cycle via `config :ravner, :endpoint`.

## [0.18.3] - 2026-11-17

### Fixed

- **Scan Completion Crash & Error Popup Handling (`DomainLive.Show`, `ScanCoordinator`)**:
  - Updated `DomainLive.Show.reload_domain/2` to use `Domains.get_domain_with_preloads!/1` so `:application` is always preloaded after scan completion, preventing `KeyError` crashes in `ShowTechnicalTab`.
  - Fixed `Protocol.UndefinedError` in `ScanCoordinator.handle_scan_done/4` when interpolating `{:dns, :no_ips}` and added human-readable formatting for atom/tuple errors from `Scans.Dns` and `Scans.Http`.
  - Consolidated `"Run all scans"` (`:all`) flash notifications into a single summary flash instead of overwriting four consecutive flashes.
  - Added `notify_flash/3` in `SecurityPostureComponent` so LiveComponent errors and status updates propagate to the parent LiveView flash.
  - Prevented failed A11y/Lighthouse scans from overwriting the latest completed scan in UI state and guarded `Calendar.strftime/2` against `nil` `completed_at` in `ScanQualityPanels`.
  - Enabled live PubSub updates on `A11yReport` and `LighthouseReport` after clicking rescan.

### Changed

- **Lifecycle Scan Gating & Ecosystem Security Summary**:
  - Enforced `Domain.scannable?/1` (`[:priority, :active, :under_review]`) across `ScanCoordinator`, `ScanPanel`, `SecurityPostureComponent`, `SecurityReport`, `SelectionCoordinator`, `A11y`, and `Lighthouse`, and deduplicated `external_redirect?/2` via `Ravner.Scans.external_redirect?/2`.
  - Filtered `SecurityScans.portfolio_security_summary/1` to scannable lifecycle states so archived, placeholder, and redirect domains are excluded from ecosystem security metrics.
- **Governance & Permission UX Consistency**:
  - Unified disabled button states and tooltips across `ScanPanel`, `ScanQualityPanels`, `LifecycleDropdown`, `IndexRow`, and `ShowGovernanceTab` (`Brand`, `Organization`, `Project` selects and `Read-only` indicator) when the actor lacks `can_scan?` or `can_manage?`.
  - Scoped `Inventory.list_*` and `Domains.suggest_domains/3` in `DomainLive.Index` to `current_scope` and added a `PageSpeed` report link in `DomainLive.Show`.
  - Flattened `SecurityRunner.run_light_pipeline/4` into a single `with` pipeline and replaced raw `String.to_existing_atom/1` tab parsing in `SecurityReport` with an explicit map.

## [0.18.2] - 2026-10-27

### Changed

- **Domain LiveView HEEx Template Modularization**:
  - Extracted the Technical Overview and Ownership & Governance tabs from `lib/ravner_web/live/domain_live/show.html.heex` into dedicated functional component modules (`RavnerWeb.DomainLive.ShowTechnicalTab` and `RavnerWeb.DomainLive.ShowGovernanceTab`), reducing `show.html.heex` from 2,041 lines to 250 lines (-88%).
  - Extracted the Faceted Search Sidebar, stream row item, and Bulk/Domain modals from `lib/ravner_web/live/domain_live/index.html.heex` into dedicated functional component modules (`RavnerWeb.DomainLive.IndexSidebar`, `RavnerWeb.DomainLive.IndexRow`, and `RavnerWeb.DomainLive.IndexModals`), reducing `index.html.heex` from 1,441 lines to 530 lines (-63%).

## [0.18.1] - 2026-10-27

### Fixed

- **Bulk & Scan Visible Crash with "Include Subdomains" Enabled**:
  - Preloaded `:subdomains` in `Ravner.Domains.list_domains_by_ids/2` and guarded unloaded `#Ash.NotLoaded{}` relationships in `RavnerWeb.DomainLive.SelectionCoordinator` and `Ravner.Domains.to_csv/1` to prevent `Protocol.UndefinedError` when scanning or modifying visible/selected domains with subdomains included.

## [0.18.0] - 2026-10-26

### Added

- **Governance Audit Trail for People & Project Roles (`AshPaperTrail`)**:
  - Enabled `AshPaperTrail.Resource` on `Ravner.Inventory.Person` and `Ravner.Inventory.ProjectRole` with dedicated `people_versions` and `project_roles_versions` tables.
  - Added `Ravner.Inventory.list_person_versions/1` and `Ravner.Inventory.list_project_role_versions/1` to inspect identity and role assignment revisions.
- **Centralized Ash-to-Ecto Error Translation (`Ravner.AshErrorHelpers`)**:
  - Added `Ravner.AshErrorHelpers.to_ecto_changeset/2` to map `Ash.Error.Invalid`, `Ash.Error.Forbidden`, and unknown Ash errors directly onto `Ecto.Changeset` field and base errors across `Ravner.Domains`, `Ravner.Inventory`, and `Ravner.Accounts`.
- **Oban Dispatcher Unit Test Suite**:
  - Added comprehensive unit tests in `test/ravner/workers/dispatchers_test.exs` covering `HeartbeatDispatcher`, `DomainCheckDispatcher`, `HttpxScanDispatcher`, `DnsxScanDispatcher`, `SslCheckDispatcher`, `SecurityScanDispatcher`, `A11yScanDispatcher`, `LighthouseScanDispatcher`, `HeartbeatRetentionWorker`, and `UptimeNotificationWorker`.
- **Architectural Hardening & Remediation Documentation**:
  - Added [`documentation/architecture/hardening-and-remediation-plan.md`](documentation/architecture/hardening-and-remediation-plan.md) documenting the 6-phase security, governance, and scalability rollout.

### Changed

- **LiveView Streams for Domain Inventory (`RavnerWeb.DomainLive.Index`)**:
  - Migrated the domain listing table in `DomainLive.Index` to `@streams.domains` (`phx-update="stream"`) with scalar `@domains_count` and `@domains_empty?` assigns to prevent BEAM process memory ballooning on large inventories.
- **Oban-Orchestrated Subdomain Batch Scanning (`RavnerWeb.DomainLive.ScanCoordinator`)**:
  - Replaced unthrottled `Task.Supervisor` fan-out in `handle_scan_all_subdomains/1` with `Oban.insert_all/1` jobs on `Ravner.Workers.ScanWorker` and `Phoenix.PubSub` progress notifications on `DomainLive.Show`.
- **Admin User Management Form (`RavnerWeb.AdminLive.Users`)**:
  - Migrated the user role/supervisor edit form to `AshPhoenix.Form.for_update/3` backed by `Ravner.Accounts.UserResource` (`:admin_update`).
- **Process Group (`PGID`) Isolation & Portable Session Leader (`Ravner.SystemCommand`)**:
  - Extended `Ravner.SystemCommand.run_with_timeout/4` with custom `env` support, direct absolute executable paths, and native `setsid` binary detection with `perl` fallback for minimal container images.
  - Routed external CLI invocations in `Ravner.Admin.Backups`, `Ravner.ApiKeys`, and `RavnerWeb.AdminLive.Settings` (using `Path.wildcard/2` and `start_async/3`) through `Ravner.SystemCommand`.
- **Tailwind CSS v4 Native Styling (`assets/css/app.css`)**:
  - Replaced all `@apply` directives with native CSS properties and Tailwind v4 theme variables (`var(--color-neutral-*)`).
- **Static Typing & Code Hygiene**:
  - Completed `@spec` annotations across public functions in `Ravner.Domains`, `Ravner.Inventory`, `Ravner.Accounts`, `Ravner.ApiKeys`, `Ravner.A11y`, `Ravner.Lighthouse`, and `Ravner.Uptime`.
  - Replaced runtime `String.to_atom/1` in `Ravner.Scans.Dns` with compile-time atoms and dynamically resolved the OpenAPI specification version in `RavnerWeb.AshJsonApiRouter` from `Application.spec(:ravner, :vsn)`.
  - Removed orphaned `lib/ravner_web/live/domain_live/form_component.html.heex`.

### Fixed

- **Real-Time Activity Drawer Telemetry for Quick & Background Scans**:
  - Propagated `user_id` from `SelectionCoordinator` and `ScanCoordinator` into `ScanWorker`, `A11yScanWorker`, and `LighthouseScanWorker`, and into the `Task.async` RDAP lookup in `Ravner.Scans.run_quick_scan/1`, so `RavnerWeb.ActivityDrawerLive` receives real-time step-by-step progress.
  - Added start, completion, and failure activity events to `Ravner.Scans.run_quick_scan/1`, `Ravner.Scans.Http.run_httpx_scan/1`, and `Ravner.Scans.Ssl.run/1`.
- **Manual Quick Scan Blocked by Completed Oban Jobs**:
  - Scoped `Ravner.Workers.ScanWorker` uniqueness to `states: :incomplete` (`period: 1_800`) so completed scans no longer silently suppress subsequent manual quick scans for 30 minutes.

### Security

- **Default Ash Domain Authorization & Child Resource Policies**:
  - Enabled `authorize(:by_default)` on `Ravner.Domains.AshDomain` and `Ravner.Inventory.AshDomain`.
  - Added `Ash.Policy.Authorizer` and `Ravner.Accounts.ScopeReadCheck` policies to `DnsRecord`, `TechEvidence`, `DiscoveredUrl`, `DomainTag`, and `DomainMetadata` to prevent cross-scope data exposure via Ash/MCP queries.
  - Updated `ScopeReadCheck.filter/3` to fail closed (`false`) when `actor` is `nil` and to accept pre-resolved `%Ravner.Accounts.Scope{}` structs directly.
- **CSRF Protection on Masquerade Termination**:
  - Removed state-changing `GET /admin/unmasquerade` route in `RavnerWeb.Router`, restricting session unmasquerading to CSRF-protected `POST` and `DELETE` requests.
- **Binary Session Token Integrity in `RequireMcpAuth`**:
  - Preserved 32-byte raw binary session tokens without `String.trim/1` corruption when leading or trailing bytes match ASCII whitespace characters.

## [0.17.3] - 2026-10-24

### Fixed

- **Technology filter click handler** — Missing `"technology"` case in `toggle_facet` event handler caused silent failure when clicking tech facets.

## [0.17.2] - 2026-10-21

### Added

- **Hierarchical technology filter** — Technologies now grouped by base name with expandable versions (PHP → PHP 7.4.33, PHP 8.1.6). Click base name to filter all versions, or expand to filter specific version. Comma-separated tech strings split into individual entries.

### Fixed

- **Redirect/placeholder domains excluded from risk scoring** — `RiskScore.recalculate_for_domain/1` now returns N/A for domains where `Domain.hide_scoring?/1` is true (placeholder, redirect_internal, redirect_external). Previously these domains had misleading security ratings.
- **Technology filter noise** — Filtered out marketing text, company names (GmbH, Inc.), Elementor plugin settings, and other non-technology entries from tech_stack display.

## [0.17.1] - 2026-10-21

### Fixed

- **Bulk scan crash on listing** — `ScanWorker.finish_scan` lacked clause for raw map result from `run_quick_scan`, causing `FunctionClauseError`. Added `finish_scan(%{} = _result, ...)` clause.
- **Stuck spinning icons after scan failure** — Crash prevented PubSub notification, leaving UI in scanning state. Now properly notifies on all result types.
- **Excessive scan retries** — Added `max_attempts: 3` to `ScanWorker` (was Oban default of 20).

## [0.17.0] - 2026-10-21

### Added

- **Technology filtering for domain listing** — Filter domains by detected technologies (WordPress, Drupal, NextJS, PHP, Node, etc.) via new facet in sidebar. Uses PostgreSQL array overlap for `domain_metadata.tech_stack`.

- **Enhanced background jobs panel** (`/admin/jobs`):
  - Real-time executing breakdown by worker type with pulse animation.
  - Cancel button for running/scheduled jobs via `Oban.cancel_job`.
  - "Cancel All Executing" bulk action.
  - Worker type filter dropdown.
  - Domain name resolution for scan jobs instead of raw args.
  - 3-second auto-refresh for live monitoring.

### Fixed

- **Risk scoring hidden for placeholder/redirect domains** — Cyber Risk & Executive Posture card now shows "Risk Scoring Not Applicable" message instead of misleading scores.
- **Security report redirect for non-scannable domains** — Redirects placeholder/redirect domains back to domain show with info message.
- **Missing `@impl` annotation** — Added to `bulk_scan_done` handler for LiveView callback consistency.

## [0.16.1] - 2026-10-21

### Fixed

- **crt.sh timeout handling** — Timeout returns `{:error, :timeout}` instead of empty success.
- **prune_old_scans race condition** — Rewrote to atomic subqueries eliminating SELECT→DELETE race.
- **SIGKILL orphan prevention** — Heavy scans use `Task.Supervisor.start_child` with proper shutdown linkage.
- **Batch insert findings** — Added `rescue` clause catching constraint violations on duplicate inserts.
- **Hudson Rock 404 handling** — Validates response body before treating as success.
- **finalize_scan atomicity** — Wrapped scan finalization in Ecto transaction.
- **External API retries** — Added `HttpRetry` module with exponential backoff and jitter.
- **Global scan deadline** — Light scans: 5 min, heavy scans: 10 min hard limits.
- **DNS error typing** — Returns typed errors `:nxdomain`, `:timeout`, `:servfail` instead of generic failure.
- **API key startup validation** — Logs warnings for missing required keys at boot.
- **Error message truncation** — All `error_message` fields capped at 500 chars.

## [0.16.0] - 2026-10-08

### Added

- **Declarative REST API via AshJsonApi (v1.1) and OpenAPI 3.0 / Swagger UI**:
  - Implemented declarative JSON:API endpoints for digital governance & inventory:
    - `/api/v1/applications` & `/api/v1/applications/:id` (`Ravner.Inventory.Application`)
    - `/api/v1/projects` & `/api/v1/projects/:id` (`Ravner.Inventory.Project`)
    - `/api/v1/organizations` & `/api/v1/organizations/:id` (`Ravner.Inventory.Organization`)
    - `/api/v1/brands` & `/api/v1/brands/:id` (`Ravner.Inventory.Brand`)
    - `/api/v1/domains` & `/api/v1/domains/:id` (`Ravner.Domains.Domain`)
  - Automated OpenAPI 3.0 specification derivation at `/api/v1/open_api`.
  - Mounted interactive **Swagger UI** under `/api/swagger-ui`.
  - Added direct link to Swagger UI with `OpenAPI` badge under the Admin top navigation dropdown.
  - Documented architectural decision in [`ADR 0007`](documentation/architecture/adr/0007-ash-json-api-openapi-swagger-architecture.md) establishing the "fire-and-forget" contract automation and decoupling from Schema.org.

- **Enterprise API Token Governance & Perimeter Defense (ADR 0008)**:
  - Added dedicated Admin UI for managing programmatic API tokens (`RavnerWeb.AdminLive.ApiTokens`) at `~p"/admin/api-tokens"`.
  - Secure by default: programmatic tokens default to `:viewer` (read-only) and `GET /api/v1/*` path scoping, requiring deliberate admin action to elevate privileges.
  - Granular perimeter control: source IP and CIDR subnet allowlisting (e.g. `192.168.1.50`, `10.0.0.0/16`) and HTTP method/URL path pattern scoping (e.g. `GET /api/v1/*`, `POST /api/v1/domains`).
  - Cryptographic credential security: raw token secret (`rav_live_...`) is shown strictly once to the administrator upon generation; database stores only irreversible SHA-256 digests.
  - Immediate lifecycle revocation and automatic expiry enforcement.
  - Centralized Ash policy enforcement on token actions restricted exclusively to `:admin` actors.
  - Documented decision in [`ADR 0008`](documentation/architecture/adr/0008-api-token-governance-source-and-url-scoping.md).

- **Digital Landscape & Enterprise Architecture Metamodel (BDAT / ArchiMate 3.1)**:
  - 12 new Ash governance resources: `Application`, `Datastore`, `HostingEnvironment`, `Registrar`, `NetworkAccess`, `ExternalService`, `ValueStream`, `BusinessCapability`, `ArchitectureConstraint`, and join resources.
  - AshPaperTrail enabled across digital landscape resources to trace modifications and regulatory changes.
  - Policy-as-Code constraints for European Accessibility Act (EAA / WCAG 2.1 AA), NIS2, DORA, and GDPR compliance.
  - Interactive UML-like architecture diagrams rendered dynamically via Mermaid in LiveView (`Ravner.Architecture.MermaidSerializer`).
  - Standard Open Group ArchiMate 3.1 Model Exchange XML exporter (`Ravner.Architecture.ArchiMateSerializer`) for ADOIT, Archi, and enterprise GRC platforms via `GET /projects/:project_id/export/archimate`.

- **Dedicated Application Management Hub** (`RavnerWeb.OwnershipLive.ApplicationShow`):
  - Accessible at `~p"/ownership/applications/:id"`.
  - Comprehensive workload management: edit metadata (type, criticality, lifecycle, hosting node).
  - Attached domains management with real-time candidate search, quick attach, and detach actions.
  - Datastore provisioning (PostgreSQL, Redis, MySQL, S3, MongoDB, Elasticsearch) with role assignment.
  - External SaaS/PaaS service linking (e.g. Stripe, Gadget.dev, Fivetran).
  - Policy-as-Code constraint registration and compliance tracking.
  - Audit trail viewing with historical revisions from `AshPaperTrail`.

- **Enterprise Landscape Catalog** (`RavnerWeb.OwnershipLive.Landscape`):
  - Accessible at `~p"/ownership/landscape"`.
  - Filterable catalog of applications with type filters (`storefront`, `api`, `cms`, `crm`, `pim`, `erp`, `portal`, etc.).
  - Strategic value stream overview and business capability mapping.
  - Direct deep links to manage individual applications and project topology views.

### Changed

- **Global Navigation Restructuring** (`root.html.heex`):
  - Reorganized top navigation into semantic hierarchy:
    - **Dashboard**: Unified overview.
    - **Inventory**: Dropdown linking Domains, Applications, and Code Repositories.
    - **Governance**: Dropdown linking Digital Landscape (BDAT), Brands & Organizations, and Delivery Hierarchy / Projects.
    - **Uptime**: Uptime and health monitoring.
    - **Admin**: Dedicated system administration (users, invites, telemetry, breach findings, certificates, jobs, settings).
- **Project Show Experience** (`OwnershipLive.ProjectShow`):
  - Added dedicated *Landscape* tab with live Mermaid topology, ArchiMate export button, and application cards linking directly to the management hub.
  - Integrated `+ Add Application` modal backed by `AshPhoenix.Form`.
- **Domain Overview** (`DomainLive.Show`):
  - Added registrar attribution badge and workload application indicators.

### Fixed

- **Breach Findings Admin UI** (`AdminLive.BreachFindingsLive`):
  - Added missing HTML template with table view and status actions
  - Fixed DB sorting (moved from in-memory `Enum.sort_by` to `order_by`)
  - Restored `/admin/certificates` route accidentally removed in previous commit
  - Admin navigation now includes both Breach Findings and SSL Certificates

## [0.15.0] - 2026-09-28

### Added

- **Redirect Lifecycle States** (`Ravner.Domains.Domain`):
  - New lifecycle states: `redirect_internal`, `redirect_external`
  - New fields: `redirect_target_url`, `redirect_target_domain_id`
  - Helper functions: `redirect?/1`, `redirect_internal?/1`, `redirect_external?/1`
  - `hide_scoring?/1` predicate for placeholder and redirect domains

- **Auto-Detection of Redirects** (`Ravner.Scans.Http`):
  - HTTP scans auto-detect redirects and set lifecycle state
  - Internal redirect: target host exists in DB, links to target domain
  - External redirect: target host not in DB
  - Stores redirect target URL and domain reference

- **Ownership Inheritance for Redirects** (`DomainLive.Show`):
  - Internal redirect domains display read-only inherited ownership
  - Brand, Organization, Project shown from target with "(inherited)" label
  - Links to target domain for navigation

- **Lighthouse Stale Scan Cleanup** (`Ravner.Lighthouse`):
  - `cleanup_stale_scans/0` marks scans stuck >5 min as failed
  - Called on domain show page alongside SecurityScans cleanup

### Fixed

- **VCS Domain Panel** (`VcsPanel`):
  - Updated to use new `token_type`/`repo_slug` form (removed legacy username field)

- **VCS Multiple Repository Tokens** (`VcsIntegration`):
  - Allow multiple repository tokens per workspace via partial unique indexes
  - Separate constraints for workspace vs repository tokens

### Changed

- **Security Posture for Redirects** (`SecurityPostureComponent`):
  - Placeholder and redirect domains show simplified message instead of scan controls
  - Internal redirects link to target domain
  - External redirects show target URL

- **Lifecycle Dropdown** (`DomainComponents`):
  - Added redirect states with distinct colors (sky/indigo)

## [0.14.0] - 2026-09-28

### Added

- **Repository-Scoped Bitbucket Access Tokens** (`VcsIntegration`, `Bitbucket`):
  - New `token_type` field: `workspace` (premium) or `repository` (single repo)
  - New `repo_slug` field for repository-scoped tokens
  - `test_connection` uses repo-specific endpoint for repository tokens
  - Settings UI with token type dropdown and conditional repo_slug input

### Removed

- **Deprecated App Password Support** (`VcsIntegration`):
  - Removed `username` field (Bitbucket App Passwords deprecated June 2026)
  - All authentication now uses Bearer tokens

### Changed

- **Generic UI Placeholders**:
  - Replaced business-specific placeholders with generic examples across VCS forms

## [0.13.0] - 2026-09-28

### Added

- **Lifecycle State Helpers** (`Ravner.Domains.Domain`):
  - `scannable_states/0` → `[:priority, :active, :under_review]`
  - `operational_states/0` → `[:priority, :active, :under_review, :placeholder]`
  - `archived_states/0` → `[:deprecated, :decommissioned, :abandoned]`
  - `scannable?/1`, `operational?/1`, `archived?/1`, `placeholder?/1` predicates

- **GUI Filter Toggles** (`DomainLive.Index`):
  - "Show archived" toggle to include deprecated/decommissioned/abandoned domains
  - "Hide placeholders" toggle to exclude placeholder domains
  - Default view now hides archived states for cleaner listings

### Changed

- **Scan Dispatchers Filter by Lifecycle** (`SecurityScanDispatcher`, `HttpxScanDispatcher`, `DnsxScanDispatcher`):
  - All scheduled scan dispatchers now filter to scannable states only
  - Placeholder, deprecated, decommissioned, and abandoned domains excluded from automatic scans

- **Report Views Filter by Lifecycle** (`Certificates`, `DomainRegistrations`):
  - Certificate and domain registration reports now show only operational domains
  - Archived domains excluded from expiration alerts and reports

- **Subdomain Inheritance** (`Ravner.Scans`):
  - New subdomains inherit parent's lifecycle state (archived states → `:under_review`)
  - New subdomains inherit parent's ownership (project_id, brand_id, organization_id)

## [0.12.0] - 2026-09-27

### Added

- **Model Context Protocol (MCP) Server for Ash Governance Domains** (`AshAi.Mcp.Router`, `RavnerWeb.Plugs.RequireMcpAuth`, ADR 0005):
  - Native Model Context Protocol (MCP) server integration using official `ash_ai` and `req_llm`, mounted at `/mcp` with Streamable HTTP and JSON-RPC 2.0 support.
  - Multi-tier authentication pipeline (`RequireMcpAuth`) supporting Bearer tokens, `X-API-Key`, `X-MCP-Token`, Basic Auth, and user session tokens with constant-time comparison (`Plug.Crypto.secure_compare/2`).
  - Automatic actor propagation (`Ash.PlugHelpers.set_actor/2`) to all Ash action invocations, ensuring strict declarative policy enforcement (`Ash.Policy.Authorizer`) and automated compliance audit logging (`AshPaperTrail`).
  - Governance tool catalog exposing 20 curated tools across `Ravner.Domains.AshDomain`, `Ravner.Inventory.AshDomain`, and `Ravner.Accounts.AshDomain` with explicit `select:` projection schemas.
  - Full adherence to the Hybrid Architecture "Stop Line" mandate, strictly keeping background scanner orchestration, external command execution, and Oban workers on pure Ecto/Oban while exposing only governance resources to LLMs.
  - Comprehensive integration test suite verifying handshake, tool listing, tool execution, role-based authorization rejection, and PaperTrail audit logging.

### Changed

- **Major Codebase Declutter** - Extracted coordinator modules to eliminate god objects and code duplication:
  - `RavnerWeb.VcsCoordinator` (299 LOC): Shared VCS sync, scan, connection, and modal logic across VcsPanel, ProjectShow, and AdminLive.Repositories.
  - `RavnerWeb.DomainLive.SelectionCoordinator` (358 LOC): Selection mode, bulk actions, and quick scan handling from DomainLive.Index.
  - `Ravner.Domains.SyncCoordinator` (226 LOC): DNS records, tech evidence, VCS tech, and URL batch sync operations.
  - `Ravner.Domains.ContactResolver` (327 LOC): Contact candidates, team lookup, and 3-tier escalation chain resolution.
  - `DomainLive.Index`: 1077 → 786 LOC (-27%)
  - `Ravner.Domains`: 1745 → 1190 LOC (-32%)

## [0.11.1] - 2026-09-27

### Fixed

- **ScanPanel LiveComponent Event Routing** (`RavnerWeb.DomainLive.ScanPanel`):
  - Added missing `phx-target={@myself}` to all scan buttons and scheduling form, ensuring events are handled by the component instead of bubbling to parent LiveView.
  - Fixed dead code in ScanPanel handlers that were never executed due to missing `phx-target`.

### Changed

- **ScanCoordinator Flash Compatibility** (`RavnerWeb.DomainLive.ScanCoordinator`):
  - Introduced `notify_flash/3` helper that works for both LiveView and LiveComponent contexts by sending `{:put_flash, kind, msg}` to parent process.
  - All `handle_scan_*` functions now use `notify_flash/3` for component compatibility.

- **Domain Show Declutter** (`RavnerWeb.DomainLive.Show`):
  - Removed 9 duplicate scan event handlers now properly delegated to ScanPanel component.
  - Reduced module size from 1,513 LOC to 529 LOC (65% reduction).
  - Retained only `scan_all_subdomains` handler used by `DomainComponents` subdomain bulk scan.

- **VcsPanel Flash Helper** (`RavnerWeb.DomainLive.VcsPanel`):
  - Renamed local `put_flash/3` to `notify_flash/3` to avoid conflict with imported `Phoenix.LiveView.put_flash/3`.

## [0.11.0] - 2026-09-26

### Added

- **CycloneDX 1.5 JSON SBOM Generation & Export** (`Ravner.Scans.SbomSerializer`, `RavnerWeb.SbomController`):
  - Automated, standards-compliant CycloneDX 1.5 JSON Software Bill of Materials generation meeting EU CRA, NIS2, and SOC2 software supply chain compliance requirements.
  - Deterministic Package URL (PURL) generation across Hex, npm, PyPI, Cargo, Go, Composer, and Gem ecosystems.
  - Secure download endpoints (`/admin/projects/:id/sbom.json` and `/admin/repositories/:id/sbom.json`) with RFC-compliant `application/vnd.cyclonedx+json` MIME typing and Ash actor authorization.
  - UI export action buttons on Project detail and Repository inspection cards.

- **In-Process VCS Hardcoded Secrets Detection & Triage** (`Ravner.Scans.SecretsScanner`):
  - High-precision pattern rules detecting AWS Access Keys, RSA/EC Private Keys, Slack Tokens & Webhooks, Database Connection URIs, GitHub/GitLab Tokens, and generic credentials in candidate VCS files.
  - Shannon entropy calculator (`shannon_entropy/1`) identifying high-entropy credential assignments while filtering placeholders and sample configs.
  - Secure cryptographic fingerprinting (`SHA-256`) and front-end masking (`mask_secret/1`) ensuring raw secrets never touch logs, DB, or client browsers.
  - Relational persistence in normalized `project_repository_secrets` table with status workflow (`active`, `resolved`, `false_positive`).
  - Interactive LiveView inspection modal for repository secrets triage and remediation.
  - Automated domain security scan integration registering `"repo_secrets"` findings into domain vulnerability reports.

- **Multi-Channel Webhook Dispatcher & ChatOps** (`Ravner.Notifications.WebhookDispatcher`):
  - Async Oban delivery (`WebhookNotificationWorker`) of critical CVE alerts, leaked secret findings, and SSL expiration warnings.
  - Native rich formatting adapters for Slack Block Kit, Microsoft Teams (Adaptive Cards v1.4), Discord, and Generic JSON (CloudEvents 1.0).
  - Robust SSRF protection blocking RFC1918 private subnets, AWS/cloud metadata services (`169.254.169.254`), loopbacks, and non-HTTP protocols.
  - HMAC-SHA256 signature verification via `X-Ravner-Signature-256` header.
  - Channel management UI in `RavnerWeb.AdminLive.UptimeNotifications` with interactive "Send Test Webhook" ping action.

- **Deterministic Cyber Risk & Executive Posture Scoring Engine** (`Ravner.Governance.RiskScore`):
  - Normalized 0–100 cyber risk index formula evaluating CVE impact, active leaked credentials, TLS/SSL certificate hygiene, missing security headers (HSTS, CSP, X-Frame-Options), downtime SLA, and exposed sensitive ports.
  - Executive letter grades: A+ (95–100), A (90–94), B (80–89), C (65–79), D (50–64), F (<50) with standardized Tailwind styling.
  - Normalized persistence in `domain_metadata` (`risk_score`, `risk_grade`, `risk_deductions`, `risk_drivers`).
  - Project-level aggregation (`calculate_for_project/1`) summarizing posture across all linked domains and repositories.
  - Automated recalculation hooks on security scan completion, SCA dependency scans, and secret triage status changes.
  - UI integration: executive grade badges on `/domains`, comprehensive Cyber Risk Posture Card on `/domains/:id` with on-demand recalculation, and posture metrics on `/ownership/projects/:id`.

- **Repository Dependency Vulnerability Scanner (Software Composition Analysis via OSV.dev)**:
  - Multi-ecosystem lockfile & manifest parsing (`Ravner.Scans.ManifestParser`): automatic detection and parsing of dependency graphs across 11 package lockfiles and manifests (`mix.lock`, `package-lock.json`, `yarn.lock`, `pnpm-lock.yaml`, `requirements.txt`, `composer.lock`, `go.mod`, `Cargo.lock`, `Gemfile.lock`).
  - Direct VCS manifest retrieval (`Ravner.Integrations.VCS.Bitbucket.fetch_file/4`) via `:req`.
  - Zero-API-key OSV.dev correlation with two-layer caching (`Ravner.Scans.CveCache` ETS + PostgreSQL).
  - Relational vulnerability persistence in `project_repository_vulnerabilities` with roll-up counters on `project_repositories`.
  - Interactive vulnerability inspection modal and domain security report integration.

## [0.10.0] - 2026-09-21

### Added

- **Domain View Tabbed Architecture (Nordic Line-art Tabs)**:
  - Re-engineered the domain details view (`/domains/:id`) with clean, focused tabs: **Technical Overview** (`?tab=technical`), **Ownership & Governance** (`?tab=governance`), and **Audit Trail** (`?tab=audit`).
  - **Technical Overview** now presents a clean, compact technical summary with a 1-line ownership bar and immediately surfaces HTTP, DNS, Tech Stack, URLs, and Scans without visual clutter.
  - **Ownership & Governance** dedicates a focused space for domain assignments (Brand, Org, Project, PM, PO) and the 3-Tier Escalation Hierarchy with direct interactive links to manage Company and Brand Managers in `/ownership`.
  - **Audit Trail** provides a dedicated, uncluttered compliance timeline of all governance state and assignment transitions.
- **Bitbucket & VCS Repository Integration for Projects & Domains**:
  - Implemented an extensible VCS adapter layer (`Ravner.Integrations.VCS`) with Bitbucket Cloud REST API v2 support (`Ravner.Integrations.VCS.Bitbucket`) via `:req`.
  - Secure zero-leak credential broker storing workspace-level credentials in `vcs_integrations` with token redaction and environment variable fallback (`BITBUCKET_WORKSPACE`, `BITBUCKET_APP_PASSWORD`), keeping sensitive tokens strictly off the client side.
  - Interactive "Link Repository" modal on Project Show (`/ownership/projects/:id?tab=repositories`) with live Bitbucket workspace browsing, search filtering, component kind selector, and manual URL fallback.
  - Direct repository linking on Domain Show (`/domains/:id`): added `domain_id` foreign key and `is_primary` flag on `project_repositories`, enabling code repos to be attached directly to a domain or inherited from its assigned project.
  - Multi-repository support per domain: domains can link multiple repositories (e.g. backend API, frontend web, microservices) with explicit primary vs. component designations, 1-click primary designation changes, and per-repo sync and unlink actions.
  - Enriched Project Repositories List (`/ownership/projects/:id?tab=repositories`): displays repositories hanging directly on the project as "Project-wide" or with a clickable domain link and `(Primary)` indicator if attached to a domain.
  - Interactive "Source Code & Repositories" card in Technical Overview (`?tab=technical`) and quick links in the ownership bar, supporting 1-click project repo linking, live Bitbucket search, manual URL entry, on-demand synchronization, and unlinking.
  - Automated Multi-Repository Tech Stack Aggregation: syncing or linking/unlinking repositories automatically detects technologies across all linked repositories and aggregates them into `domain_tech_evidence` as 100% confidence ground-truth evidence (`vcs:provider`), preserving HTTP crawler observations while updating `domain_metadata.tech_stack`.
  - Real-time commit pulse tracking showing latest commit hash, commit message, author, and relative timestamp per repository.
  - On-demand synchronization (`sync_repo`) and unlinking (`unlink_repo`) actions for project managers and administrators.
- **Brand & Company Management & Security Risk Posture**:
  - Re-engineered Brand Manager and Company Manager designation UX with live candidate search and 1-click selection cards in modals, backed by fallback select dropdowns.
  - Added prominent actionable callouts with direct "Assign Now" buttons on unassigned leadership cards.
  - Aggregated security risk posture metrics (`domains_at_risk_count`, `critical_count`, `high_count`) per Brand and Company, prominently integrated into stats counter headers.
  - Enriched domains lists on Brand Show and Organization Show with scanner-observed technical status indicators, lifecycle state dots, and organization/project badges.
  - Added unmanaged manager alerts to the `/ownership` overview cards and "Needs Attention" sidebar for brands and organizations without designated managers.

### Fixed

- **CVE lookup false positives** — Fixed an issue where empty version strings (`""`) in technology evidence were queried against OSV.dev, returning all historical vulnerabilities for unversioned packages (e.g. PHP).
- **Direct vs. implied tech distinction** — Technologies inferred via Wappalyzer `implies` rules (e.g. PHP from CMSs, Node.js from Express) are now tagged as `wappalyzer:implied` with 50% confidence, displayed with an `implied` badge in UI, and excluded from passive CVE queries unless direct version evidence exists.
- **Debian wontfix CVE filtering** — Filtered out unconstrained Debian advisories with `introduced: "0"` and no `fixed` event that erroneously matched all Nginx/Apache versions.
- **Database cleanup** — Added migration normalizing empty version strings to `NULL` and purging legacy false-positive CVE scan findings.
- **Client-side & JavaScript redirect following** — The HTTP scanner (`Ravner.Scans.Http`) now detects and follows client-side redirects (JavaScript `window.location` and `<meta http-equiv="refresh">`) on stub/landing pages. Domains returning HTTP 200 with JavaScript redirects to parking platforms (e.g. GoDaddy/Afternic for-sale pages) or external forms are now correctly resolved and marked as `:redirect` instead of `:reachable`.


## [0.9.1] - 2026-09-17

### Added

- **Direct Manager Assignment Workflows** — Reworked Brand and Company (Organization) views with fast inline and modal management controls:
  - Interactive manager assignment modals on Brand Show (`/ownership/brands/:id`) and Organization Show (`/ownership/organizations/:id`).
  - Single-click quick unassign actions with confirmation safeguards.
  - Reactive live updates in headers, leadership cards, and audit timelines without leaving the page.
- **Brand & Company Views Rework & 3-Tier Escalation Hierarchy**:
  - Re-engineered Brand Show with prominent **Brand Leadership & Escalation Hierarchy** card, displaying the designated Brand Manager and visual 3-tier escalation model (Frontline Companies ➔ Brand Portfolio ➔ Execution Layer).
  - Re-engineered Organization Show with **Company Leadership & Escalation Path** card, explicitly showing parent brand escalation routing and Brand Manager contacts.
  - Added dedicated **Governance Audit Trail** tabs on both Brand and Organization show pages consuming `AshPaperTrail` version logs.
- **Top-Level Navigation Promotion**:
  - Promoted `Ownership` to the primary top-level navigation bar alongside `Domains` and `Dashboard`.

### Fixed

- **Governance Audit Trail Timeline Layout & Contrast**:
  - Re-architected timeline from brittle negative positioning to a structured 2-column flex layout (`gap-3.5`), preventing dot indicators from overlapping event titles and text.
  - Fixed white-on-white and low contrast rendering by providing explicit high-contrast action borders and solid inner dots across all governance actions (`:set_lifecycle`, `:create`, `:update`, `:assign_contacts`, `:assign_brand_manager`, `:assign_manager`).
- **Dashboard High-Risk Security Banner Layout**:
  - Re-engineered the security alert card on `/dashboard` with balanced typography, visual hierarchy, metric summary chips (Critical, High, At Risk), and integrated threat inspection action.

## [0.9.0] - 2026-09-17

### Added

- **Brand Manager & Organization Manager Assignments** — Enhanced organizational governance with designated leaders at brand and organization levels:
  - `Ravner.Inventory.Brand`: Added `brand_manager_id` attribute, `belongs_to :brand_manager, Person` relationship, and explicit Ash action `:assign_brand_manager` tracked by `AshPaperTrail` in `brands_versions`.
  - `Ravner.Inventory.Organization`: Added `manager_id` attribute, `belongs_to :manager, Person` relationship, and explicit Ash action `:assign_manager` tracked by `AshPaperTrail` in `organizations_versions`.
  - Context APIs: Added `Ravner.Inventory.assign_brand_manager/3` and `Ravner.Inventory.assign_organization_manager/3` with `@spec` annotations.
- **3-Tier Governance Escalation Hierarchy** — Structured operational, corporate, and executive escalation chain across all managed domains:
  - Level 1 · Operational: Project Manager (`pm_email`) & Product Owner (`po_email`) assigned from Project roles.
  - Level 2 · Company / Organization: Organization Manager (`organization.manager`).
  - Level 3 · Executive / Brand: Brand Manager (`brand.brand_manager`).
  - Added `Ravner.Domains.domain_escalation_chain/1` to compute and resolve the complete 3-tier hierarchy.
- **Governance UI Surfaces**:
  - Domain Details (`/domains/:id`): Added dedicated **Governance Escalation Hierarchy** card displaying all 3 escalation tiers with status badges, manager contact links, and organization/brand directory routing.
  - Ownership Views (`/ownership`, `/ownership/brands/:id`, `/ownership/organizations/:id`): Added designated Brand Manager and Organization Manager cards with mailto and person directory links.
  - Admin Live Forms (`/admin/brands`, `/admin/organizations`): Added Brand Manager and Organization Manager dropdown pickers populated from the `Person` directory.

## [0.8.0] - 2026-09-17

### Added

- **Enterprise Inventory Audit Trail (`AshPaperTrail`)** — Extended `AshPaperTrail` governance audit tracking across all core organizational entities:
  - `Ravner.Inventory.Brand`: Tracks creation, updates, and destruction history in `brands_versions`.
  - `Ravner.Inventory.Organization`: Tracks creation, updates, and destruction history in `organizations_versions`.
  - `Ravner.Inventory.Project`: Tracks creation, updates, and destruction history in `projects_versions`.
  - Provided explicit context APIs with `@spec` annotations: `Ravner.Inventory.list_brand_versions/1`, `list_organization_versions/1`, and `list_project_versions/1`.
- **Domain Contacts & Project Team Governance** — Unified domain contacts with the Ash Framework governance architecture and project role directory:
  - Added explicit Ash action `:assign_contacts` on `Ravner.Domains.Domain` accepting `[:pm_email, :po_email]` governed by Ash policy (`:admin` and `:editor` roles).
  - Added `Ravner.Domains.assign_domain_contacts/3` delegating to Ash and generating compliant paper trail audit entries.
  - Integrated with `Ravner.Inventory.Person` via `Ravner.Domains.find_person_by_email/1` for rich person resolution.
  - Integrated with `Ravner.Inventory.ProjectRole` via `Ravner.Domains.project_team_candidates/1` to automatically discover and categorize project team members (`:pm`, `:po`, `:all`) assigned to the domain's project.
- **Interactive Assign Contacts UI** — Added modal dialog on `DomainLive.Show` (`/domains/:id`) with:
  - Project team quick-pick suggestion chips for Project Manager and Product Owner.
  - Manual email fallback input for external contacts.
  - Reactive live updates in the Details card and Governance Audit Trail timeline.

## [0.7.0] - 2026-09-17

### Added

- **Governance Audit Trail Timeline** — Interactive vertical timeline component on the domain details page (`/domains/:id`) displaying historical state transitions and ownership assignments recorded by `AshPaperTrail` in `domains_versions`.
- **Domain Version Context API** — Added `Ravner.Domains.list_domain_versions/1` with strict type annotations and safe atom deserialization to retrieve domain audit history.
- **Native BEAM-First Security Scanner** — Implemented ADR 0001 replacing heavy Nuclei CLI execution with an in-process 4-phase scanner:
  - Phase 1: Port Discovery (`naabu` with strict top-100 limit).
  - Phase 2: Curated Probes (`Ravner.Scans.CuratedProbes`) checking 30+ sensitive exposure endpoints with 4 KB memory caps.
  - Phase 3: Zero-Lag CVE Intelligence with real-time Google OSV.dev batch correlation and dual-layer caching (ETS + PostgreSQL).
  - Phase 4: TLS & Header Security Audit (`Ravner.Scans.TlsHeaderAudit`) detecting deprecated TLS 1.0/1.1 protocols and verifying modern HTTP security headers.
- **Dedicated Security Report** — Full-page technical finding analysis at `/domains/:id/security` with categorized tabs (Vulnerabilities, Sensitive Exposures, TLS & Headers, Open Ports, Darknet Breaches).
- **Bulk Security Scanning** — Support for multi-domain batch security scanning on `/domains` using `Task.async_stream` with configurable concurrency and synchronous domain task execution (`SecurityRunner.run_security_scan_sync/3`).
- **Security & Threat Posture Dashboard** — High-level portfolio threat intelligence widget and dedicated tab on `DashboardLive.Index`.

### Changed

- **UI Button Label Consistency** — Shortened long inspection button label to `"View Security Report"` with `whitespace-nowrap` to prevent line wrapping across screen sizes.
- **Breach Intelligence Separation** — Decoupled darknet email breach lookups from vulnerability scans to prevent state overwriting in domain posture drawer.

### Added

- **Full dark theme** — All 15 LiveView page templates now have `dark:` Tailwind variants. Surfaces, borders, text, hovers, active toggles, modals, filter chips, and pagination all adapt to dark mode. Toggle via the header moon/sun icon.
- **Keyboard-accessible admin dropdown** — Implemented WAI-ARIA Menu Button pattern: `tabindex="-1"` on menu items (arrow-key nav only), `aria-controls`, `focusout` handler for Tab, Home/End key support, fixed ArrowUp bug.
- **Focus-visible indicators** — Global `:focus-visible` outline rule for all interactive elements with dark mode variant.
- **Nav link contrast** — Inactive nav links upgraded from `neutral-500` to `neutral-600` for WCAG AA compliance.

## [0.6.2] - 2026-06-25

### Fixed

- **Typography accessibility** — Bumped body/data text from `font-light` (300) to `font-normal` (400) for WCAG-compliant readability. Thin weight preserved only on decorative uppercase labels, H1 headings, and buttons where large size or letter-spacing compensate.

## [0.6.1] - 2026-06-25

### Fixed

- **Account settings discoverability** — Added visible "Account" link in the navigation for all authenticated users. Previously, non-admin users had no UI path to change their password or email (the route existed but was undiscoverable).

## [0.6.0] - 2026-06-14

### Added

- **Ownership Hierarchy Section** — New `/ownership` read-only views for navigating Brand → Organization → Project → People relationships with drill-down navigation, aggregated stats, and breadcrumbs. Separate from admin CRUD pages.
- **Admin Password Reset** — Three options for resetting user passwords from the admin panel: send a token-based reset link via email, generate and email a random password, or manually set a password.
- **User Deletion (Admin)** — Admins can delete users with built-in safeguards: cannot delete yourself, cannot delete the last admin.
- **Password Reset Flow** — New `UserResetPasswordController` with a public token-based reset form at `/users/reset-password/:token`.
- **Inactive User Lockout** — Users with `active=false` are now rejected across all authentication paths: password login, session token validation, and magic link login.
- **Role-Based UI Visibility** — Edit buttons in ownership views (Brand, Organization, Project, Person) are now conditionally rendered only for admin/editor roles.
- **Scan Button Access Control** — Domain scan action buttons are disabled for viewer-role users via the `scan_action_panel` component.
- **Bulk Discovery Tool Restriction** — "Add domain", "Import CSV", and "Scan visible" controls are hidden for viewers in the domain index view.

### Changed

- **Reset Password Token Validity** — Introduced a dedicated `@reset_password_validity_in_days` constant (1 day) instead of reusing the change-email token expiry.
- **`admin_delete_user/2` Actor Requirement** — The `:actor` option is now mandatory (raises on missing) to prevent silent use of a synthetic actor.
- **Scan Button CSS Consistency** — All scan buttons now include the viewer-disabled state in their visual class conditions (opacity, cursor), not just the `disabled` attribute.

### Fixed

- **Inactive User Session Hijack** — `get_user_by_session_token/1` now pattern-matches on `active: true`, preventing inactive users from maintaining valid sessions.
- **Magic Link for Deactivated Accounts** — Returns `{:error, :inactive}` with a user-facing message instead of silently failing.

## [0.5.0] - 2026-05-09

### Added

- **Oban-based Task Scheduling** — Integrated Oban for reliable, PostgreSQL-backed background task processing and persistent scheduling.
- **Granular Automation** — Added configurable intervals for Heartbeats (minutes), HTTP scans (days), DNS scans (days), and full Security scans (days) per domain.
- **Dispatcher Pattern** — Implemented a scalable, database-driven scheduling model that handles thousands of domains without queue bloat.
- **Uptime Heartbeats (Internal Status monitor)** — Lightweight heartbeat system for continuous availability monitoring, decoupled from heavy security scans.
- **Admin Jobs Dashboard** — A dedicated administrative view at `/admin/jobs` for real-time queue monitoring and unified schedule management.
- **Architecture Roadmap** — Documented the long-term technical evolution plan, including JSONB normalization and tooling abstraction.

### Changed

- **UI Component Decomposition** — Refactored the `DomainLive.Show` "god-file" into reusable FunctionComponents (`DomainComponents`) and a state-isolated `SecurityPostureComponent`.
- **Lean security scanner** — single `Run Security Scan` action chains httpx → naabu → tightly-scoped nuclei (critical/high only). Persists derived metadata including `open_ports`, `tech_stack`, and `hosting_platform`.
- **Documentation Overhaul** — Centralized and modernized the project documentation with a focus on engineering standards and discovery pipelines.
- **Unified Disabled State** — Scan triggers are now globally synchronized; initiating any scan type properly grays out all other triggers to prevent concurrency conflicts.

### Fixed

- **Boolean Attribute Rendering** — Fixed a `Protocol.UndefinedError` by ensuring Ecto structs are not passed directly to HTML boolean attributes.
- **Upsert Metadata Logic** — Fixed a bug where unsetting intervals to `nil` was ignored by the database during upsert operations.

## [0.4.0] - 2026-05-02

### Added

- **Strict typing and static analysis** — integrated Dialyxir and Credo into the development workflow.
- **SSL monitoring** — integrated certificate extraction (issuer, validity, status) using Erlang's `:ssl` and `:public_key`. Includes SNI support for modern TLS servers and a dedicated Admin overview page.
- **Improved scan UX** — added "Scan all subdomains" and "Scan visible" actions, grouped individual scans under a "Discovery" accordion.
- **Enhanced scan resilience** — improved HTTP error handling (recording status 0 on failures) and detection of insecure (HTTP-only) sites as errors.
- **Form validation** — missing error messages restored on registration and account settings forms.

### Changed

- **Codebase refactoring** — broken down "God Modules":
  - Extracted `DashboardStats` to its own module.
  - Refactored `Domains` query builder to use idiomatic functional pipelines.
  - Simplified `Scans` fallback logic using `Enum.find_value/3`.
- **LiveView optimization** — reduced cyclomatic complexity by using pattern matching for event handlers and extracting filter parsing logic.
- **Documentation** — added comprehensive `@spec`, `@type`, and `@doc` annotations for better human and LLM onboarding.

### Fixed

- **LiveView stability** — prevented crashes caused by unhandled or malformed background scan result messages.
- **UI bugs** — fixed broken HEEx string interpolation in the top navigation logout button.
- **Production readiness** — replaced unsafe `Mix.env()` calls in application logic with `Application.get_env/2`.

## [0.3.0] - 2026-04-28

...

[Unreleased]: https://github.com/guttenbergovitz/balebos/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/guttenbergovitz/balebos/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/guttenbergovitz/balebos/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/guttenbergovitz/balebos/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/guttenbergovitz/balebos/compare/v0.2.0...v0.3.0
