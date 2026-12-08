# Ravner Documentation Index

Welcome to the technical documentation repository for **Ravner**, the enterprise digital asset management, attack surface discovery, and infrastructure governance platform.

This index provides human operators, software engineers, and LLM-based autonomous agents with a clear roadmap of the system architecture, features, heuristics, and operational procedures.

---

## 🧭 Getting Started & Onboarding

| Document | Description | Target Audience |
|---|---|---|
| [**System Onboarding Guide**](onboarding.md) | Comprehensive introduction covering system purpose, core mental model, architectural mandates ("Stop Line"), scanner pipeline, RBAC, and developer workflows. | New Developers, Human Operators, LLM Agents |
| [**Architecture Roadmap**](architecture/roadmap.md) | Technical debt tracking, scaling boundaries, and future evolutionary milestones. | Architects, Senior Engineers |
| [**Ash Migration Plan**](architecture/ash-migration-plan.md) | Architectural strategy for enterprise governance, policy enforcement, and auditability. | Backend Engineers, Architects |
| [**Ash Migration Checklist**](architecture/ash-migration-checklist.md) | Concrete execution status of the Ash adoption plan and regression guardrails. | Engineers, Tech Leads |
| [**Hardening & Remediation Plan**](architecture/hardening-and-remediation-plan.md) | Six-phase architectural hardening rollout (completed in v0.18.0) covering security policies, audit trails, process isolation, LiveView streams, and code hygiene. | Architects, Core Engineers |
| [**Enterprise Security Governance Plan**](architecture/enterprise-security-governance-plan.md) | Step-by-step rollout plan for ADR 0004 (SBOM, repo secret scanning, ChatOps webhooks, and executive risk scoring). | Architects, Security Engineers |
| [**Observability Implementation Plan**](architecture/observability-implementation-plan.md) | Rollout plan for ADR 0003 (OpenTelemetry semantic conventions, Prometheus `/metrics`, and live telemetry inspector). | Architects, Platform Engineers |

---

## 🏛️ Architecture & System Design

Ravner is built as a hybrid architecture balancing high-throughput asynchronous ingestion with strict declarative governance:

| Area | Document | Focus |
|---|---|---|
| **External Execution Boundary** | [**Command Runner**](architecture/command-runner.md) | Process isolation (`PGID`), timeout enforcement, zombie process mitigation via `Ravner.SystemCommand`. |
| **Vulnerability Intelligence** | [**CVE Intelligence & Caching**](architecture/cve-vulnerability-intelligence.md) | Real-time upstream correlation (Google OSV.dev, GHSA, NVD), L1 ETS + L2 PostgreSQL caching, zero-payload passive matching. |
| **Task Orchestration** | [**Scheduling & Heartbeats**](architecture/scheduling-and-heartbeats.md) | Oban-driven database dispatchers, background worker pools, cron jobs, retention policies. |
| **Ash/Ecto Boundaries** | [**Ash and Ecto Domain Boundaries**](architecture/domain-boundaries.md) | Governance actions, runtime ingestion, authorization, and audit stop line. |
| **UI & Design System** | [**Synergy Design System**](architecture/design-system.md) | Atomic Design hierarchy (Tokens, Atoms, Molecules, Organisms), semantic palette, micro-typography scale, and live `/admin/design-system` showcase. |
| **Frontend Performance** | [**Frontend Performance & Responsiveness**](architecture/frontend-performance.md) | LiveView navigation, `assign_async` loading patterns, font delivery optimization, and client-side `JS` responsiveness rules. |
| **Repository & App Wiring** | [**Repository, Application & Domain Wiring**](architecture/repository-application-wiring.md) | Canonical M:N `application_repositories` graph, unified `resolve_repositories_for_domain/1` contract, and single-source-of-truth SCA/Secrets reporting. |
| **Application Topology & Docs** | [**Application Topology, Dependencies & Documentation**](architecture/application-topology-and-documentation.md) | M:N `application_domains` (`mount_path`), `application_dependencies` (upstream/downstream), `code_custody` (`internal`/`agency`), and multi-link Confluence/runbook governance. |
| **Notifications & Routing** | [**Configurable Notifications & Escalation Routing**](architecture/notifications-and-routing.md) | AES-256-GCM encrypted Email/Slack/Teams/Discord/Telegram channels, functional vs business owner routing, healthy defaults, and escalation acknowledge. |
| **Interactive Topology Graph** | [**Interactive Application Topology Graph**](architecture/application-topology-graph.md) | Self-hosted Cytoscape + Dagre topology map per application, `InfrastructureNode` (LB/WAF/CDN/VPN/Broker), Blast Radius, D2/Mermaid/SVG export, and Critical Readiness checks. |
| **Asset Triage & Bulk Classification** | [**Asset Triage & Bulk Ownership Classification**](architecture/asset-triage-and-bulk-classification.md) | Unified `/admin/triage` workbench for bulk ownership assignment across Domains, Projects, Applications, and Repositories with Ash auditability. |
| **Admin IA & Directory** | [**Admin Panel Architecture & People/Users Directory**](architecture/admin-panel-and-directory.md) | 4-section Admin sidebar shell (`<Layouts.admin_shell>`), `Person` as single source of truth for contacts, and automatic `User <-> Person` synchronization. |
| **ChatOps Mentions & Renewals** | [**ChatOps Owner Mentions, Unified Triage & Renewal Calendar**](architecture/chatops-mentions-and-renewal-calendar.md) | Native Teams/Slack/Telegram `@mention` tagging, unified admin triage for Domain Registrations & Breaches, and chronological `/admin/renewals` calendar. |
| **Risk Acceptance & Digest** | [**Risk Acceptance, Historical Trends & Executive Digest**](architecture/risk-acceptance-and-executive-digest.md) | Time-bounded `RiskException` Ash governance, daily `portfolio_risk_snapshots` trends on `/dashboard`, weekly Executive Digest, and printable readiness report. |
| **Enterprise SSO & Drift** | [**Enterprise OIDC SSO, Issue Tracker Sync & Drift Detection**](architecture/enterprise-sso-and-issue-sync.md) | Encrypted OIDC SSO (Entra ID / Google / Okta), Jira & GitHub Issues 1-click ticketing, and continuous IP/DNS/Shadow-IT drift alerting. |
| **Compliance Readiness** | [**Compliance Readiness View & 1-Click Remediation**](architecture/compliance-readiness-and-remediation.md) | Evidence-based ISO 27001:2022, NIS2, and DORA readiness evaluator (`/admin/compliance`), Audit Pack export, and 1-click remediation actions. |
| **Governance & Ownership UX** | [**Governance & Ownership UX Overhaul**](architecture/governance-and-ownership-ux.md) | Unified Governance nav, shared Ownership tabs, collapsible onboarding, Landscape governance filters/table, ApplicationShow readiness banner, and Compliance drill-down. |
| **Architecture Decisions** | [**ADR 0001: Native Lightweight Security Scanner**](architecture/adr/0001-native-lightweight-security-scanner.md) | Accepted (Implemented) — In-process BEAM security probes replacing heavy external Nuclei runs for primary monitoring. |
| | [**ADR 0002: Dual-Tree Hierarchical Scoped RBAC**](architecture/adr/0002-dual-tree-hierarchical-scoped-rbac.md) | Accepted (Implemented) — Fine-grained scoped permissions across Brand and Organization hierarchies. |
| | [**ADR 0003: Unified Observability & OpenTelemetry Architecture**](architecture/adr/0003-unified-observability-opentelemetry-architecture.md) | Accepted (Implemented) — OpenTelemetry semantic conventions, Prometheus `/metrics`, and live event inspector. |
| | [**ADR 0004: Enterprise ASM, SBOM, Secrets & Risk Engine**](architecture/adr/0004-enterprise-security-governance-extensions.md) | Accepted (Implemented) — Native CycloneDX 1.5 SBOM generator, repo secrets detection, ChatOps webhooks, and executive risk scoring. |
| | [**ADR 0005: AshAi Model Context Protocol (MCP) Server**](architecture/adr/0005-ash-ai-model-context-protocol-governance-server.md) | Accepted (Implemented) — Official `ash_ai` MCP server exposing Ash governance domains as tools for LLMs with full policy and audit enforcement. |
| | [**ADR 0006: Enterprise Architecture Modeling**](architecture/adr/0006-enterprise-architecture-modeling.md) | Accepted (Implemented) — Applications, value streams, business capabilities, datastores, and ArchiMate 3.1 XML export. |
| | [**ADR 0007: Ash JSON:API & OpenAPI Swagger Architecture**](architecture/adr/0007-ash-json-api-openapi-swagger-architecture.md) | Accepted (Implemented) — Automated JSON:API v1.1 and OpenAPI 3.0 endpoints for governance resources. |
| | [**ADR 0008: API Token Governance (Source IP & URL Scoping)**](architecture/adr/0008-api-token-governance-source-and-url-scoping.md) | Accepted (Implemented) — SHA-256 hashed enterprise API tokens with CIDR allowlists, URL path scoping, and role delegation. |
| | [**ADR 0009: Unified DX Quality Gates, Compile-Time Boundaries & Modular Consolidation**](architecture/adr/0009-dx-quality-gates-compile-time-boundaries-and-modular-consolidation.md) | Accepted (Phase 1 & Phase 2 Backend Implemented in v0.19.0–v0.19.3) — 6-gate `mix precommit` + CI, `:boundary` enforcement, AES-256-GCM encryption, `AshRunner`, and modular domain facades. |
| | [**ADR 0010: Atomic Design System ("Synergy") & Live Showcase**](architecture/adr/0010-atomic-design-system-synergy-and-live-component-showcase.md) | Accepted (Implemented in v0.20.0) — `@theme` tokens, Atomic Design components (`Atoms`, `Molecules`, `Organisms`), and live `/admin/design-system` showcase. |
| | [**ADR 0011: Frontend Responsiveness, Live Navigation & Async Loading**](architecture/adr/0011-frontend-responsiveness-live-navigation-and-async-loading.md) | Accepted (Implemented in v0.21.0) — LiveView `navigate=` shell, `assign_async` & lazy tabs, self-hosted Lato `.woff2`, and `Phoenix.LiveView.JS` + PubSub coalescing. |
| | [**ADR 0012: Canonical Repository–Application–Domain Wiring & Scan Resolution**](architecture/adr/0012-canonical-repository-application-domain-wiring-and-scan-resolution.md) | Accepted (Implemented in v0.22.0) — M:N `application_repositories`, unified `resolve_repositories_for_domain/1`, and zero-duplication SCA/Secrets reporting. |
| | [**ADR 0013: Multi-App Domain Topology, Dependencies & Documentation Governance**](architecture/adr/0013-multi-app-domain-topology-dependencies-and-documentation-governance.md) | Accepted (Implemented in v0.23.0) — M:N `application_domains`, `application_dependencies`, `code_custody`, documentation links, and UX polish. |
| | [**ADR 0014: Configurable Notification Routing, Encrypted Channels & Escalation Ack**](architecture/adr/0014-configurable-notification-routing-encrypted-channels-and-escalation-ack.md) | Accepted (Implemented in v0.24.0) — Encrypted Slack/Teams/Discord/Telegram/Email channels, role-based functional & business owner routing, healthy defaults, and downtime acknowledge. |
| | [**ADR 0015: Interactive Application Topology Graph & Infrastructure Nodes**](architecture/adr/0015-interactive-application-topology-graph-and-infrastructure-nodes.md) | Accepted (Implemented in v0.25.0) — `InfrastructureNode` (LB/WAF/CDN/VPN/Broker), Cytoscape+Dagre interactive topology map, Blast Radius, D2/Mermaid/PNG export, and Critical Readiness checks. |
| | [**ADR 0016: Asset Triage Workbench, Bulk Classification & Line-Art Iconography**](architecture/adr/0016-asset-triage-workbench-and-bulk-ownership-classification.md) | Accepted (Implemented in v0.26.0) — Bulk assignment for Domains, Projects, Applications, and Repositories via `/admin/triage`, plus strict line-art Heroicons policy (zero emoji). |
| | [**ADR 0017: Admin Information Architecture & Person/User Single Source of Truth**](architecture/adr/0017-admin-information-architecture-and-person-user-single-source-of-truth.md) | Accepted (Implemented in v0.27.0) — 4-section Admin sidebar shell, `Person` ChatOps contact fields, `DirectorySync`, and actionable Users/People directory UX. |
| | [**ADR 0018: Full-Page Application Onboarding Workbench & Technical Owners**](architecture/adr/0018-application-onboarding-workbench-and-technical-owners.md) | Accepted (Implemented in v0.28.0) — Full-page `/ownership/applications/new` & `/edit` workbench with Repo/Domain wiring and `Person` technical owners on Applications & Repositories. |
| | [**ADR 0019: Noise-Free SSL Certificate Triage & Actionable Portfolio Dashboard**](architecture/adr/0019-ssl-certificate-triage-and-actionable-dashboard.md) | Accepted (Implemented in v0.29.0) — Default `Apex, www & Priority` SSL scope, inline domain lifecycle actions on `/admin/certificates`, and Needs Attention Action Center on `/dashboard`. |
| | [**ADR 0020: ChatOps Owner Mentions, Unified Triage & Renewal Calendar**](architecture/adr/0020-chatops-owner-mentions-unified-triage-and-renewal-calendar.md) | Accepted (Implemented in v0.30.0) — Native owner `@mention` in ChatOps, unified admin triage for Domain Registrations & Breaches, and `/admin/renewals` calendar. |
| | [**ADR 0021: Risk Acceptance Governance, Historical Risk Trends & Weekly Executive Digest**](architecture/adr/0021-risk-acceptance-historical-trends-and-executive-digest.md) | Accepted (Implemented in v0.31.0) — Time-bounded `RiskException` Ash resource, daily `portfolio_risk_snapshots` trend chart, and Weekly Executive Digest + printable report. |
| | [**ADR 0022: Enterprise OIDC SSO, Issue Tracker Sync & Continuous Drift Detection**](architecture/adr/0022-enterprise-oidc-sso-and-issue-tracker-sync.md) | Accepted (Implemented in v0.32.0) — OIDC SSO (Entra ID / Google / Okta), Jira & GitHub Issues 1-click ticketing, and continuous IP/DNS/Shadow-IT drift detection. |
| | [**ADR 0023: Evidence-Based Compliance Readiness View (ISO 27001 / NIS2 / DORA) & 1-Click Remediation**](architecture/adr/0023-compliance-readiness-view-and-remediation-actions.md) | Accepted (Implemented in v0.33.0) — Live evidence-backed ISO 27001/NIS2/DORA readiness matrix (`/admin/compliance`), Audit Pack export, and 1-click Ticket/Risk actions. |
| | [**ADR 0024: Governance & Ownership UX Overhaul and Compliance Control Drill-Down**](architecture/adr/0024-governance-and-ownership-ux-overhaul.md) | Accepted (Implemented in v0.34.0) — Unified Governance nav, shared Ownership tabs, Landscape governance filters/table, ApplicationShow readiness banner, and Compliance drill-down. |
| | [**ADR 0025: Enterprise MCP API Token Authentication & Expanded Governance Tools**](architecture/adr/0025-enterprise-mcp-api-tokens-and-expanded-governance-tools.md) | Accepted (Implemented in v0.35.0) — Per-user/IP-scoped `ApiToken` auth in `/mcp`, Admin Claude Read-Only preset, and Applications/Repositories/RiskExceptions MCP tools. |
| | [**ADR 0026: Security Scanning Consistency, Deduplication & Single Source of Truth**](architecture/adr/0026-security-scanning-consistency-and-deduplication.md) | Accepted (In Progress on `feature/v0.36-security-scanning-consistency-and-deduplication`) — Decouples domain vs repo scans, unifies deduplicated domain posture, auto-resolves removed secrets, and tags distro CVE confidence. |

---

## 🚀 Features & Capabilities

Detailed specifications of core capabilities and user-facing workflows:

| Feature | Document | Key Capabilities |
|---|---|---|
| **Access Control & RBAC** | [**Access Control**](features/access-control.md) | Three-tier permissions (`:admin`, `:editor`, `:viewer`), router pipelines, Ash policies, active user lifecycle, user invitation. |
| **Governance Audit Trail** | [**Access Control & Audit Trail**](features/access-control.md#5-governance-audit-trail--compliance-ashpapertrail) | AshPaperTrail version tracking, reactive domain lifecycle & ownership timeline in LiveView. |
| **Uptime Monitoring & Alerting** | [**Uptime Monitoring**](features/uptime-monitoring.md) | Continuous heartbeats, state flip detection, `downtime_windows`, multi-channel alerts (Email via Swoosh, SMS via AWS SNS/Twilio/Log), governance notes. |
| **Bulk Operations** | [**Bulk Operations**](features/bulk-operations.md) | Multi-domain selection, bulk quick scans, bulk security scans, bulk lifecycle changes, bulk ownership assignment, bulk deletion with RBAC safeguards. |
| **Unified Security Scanner** | [**Security Scanner**](features/security-scanner.md) | Native 4-phase security pipeline (Curated Probes, TLS/Header Audit, Zero-Lag CVEs, Ports), dedicated report view, darknet breach intelligence, portfolio threat posture. |

---

## 🧠 Heuristics & Decision Logic

| Topic | Document | Contents |
|---|---|---|
| **Classification & Discovery** | [**Domain Heuristics**](heuristics/general.md) | HTTP status code mapping, lifecycle states (Priority, Active, Under Review, Deprecated, Abandoned), subdomain discovery tiering (Chaos -> HackerTarget -> crt.sh). |

---

## ⚡ Architectural Golden Rules ("The Stop Line")

When designing or modifying code in Ravner, you must observe the boundary defined in [`GEMINI.md`](../GEMINI.md) and [`AGENTS.md`](../AGENTS.md):

1. **Governance Domain (Ash Framework)**:
   - `Ravner.Inventory.*` (Brands, Organizations, Projects, People, ProjectRoles).
   - `Ravner.Accounts.*` (User governance and policies).
   - `Ravner.Domains.Domain` (Ownership assignment, lifecycle transitions, and `AshPaperTrail` auditability).
2. **Performance Runtime (Pure Ecto / Oban)**:
   - `Ravner.Scans.*`, `Ravner.SecurityScans.*` (Scanner pipelines and network probes).
   - `Ravner.Workers.*` (Oban dispatchers and scheduled workers).
   - High-volume data tables: `domain_discovered_urls`, `domain_tech_evidence`, `domain_dns_records`, `heartbeat_checks`.
   - External CLI execution via `Ravner.SystemCommand`.
