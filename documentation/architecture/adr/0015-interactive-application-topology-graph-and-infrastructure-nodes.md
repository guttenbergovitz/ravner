# 15. Interactive Application Topology Graph & Infrastructure Nodes

Date: 2026-12-07

## Status
Accepted (Implementation on `feature/interactive-application-topology`)

## Context
By `v0.24.0`, Ravner models a rich enterprise governance and technical inventory graph for applications:
- **Applications & Dependencies**: `Application` (including `criticality`: `mission_critical`, `tier_1`, `operational`, `internal`), `ApplicationDomain` (`mount_path`, `role`), `ApplicationRepository`, `ApplicationDependency` (upstream/downstream), `ApplicationDocumentationLink`, and `ExternalService`.
- **Ownership**: `Brand` → `Organization` → `Project` + `Person` (Project Manager, Product Owner, Organization Manager, Brand Manager).
- **Foundational Infrastructure**: `Datastore` (PostgreSQL, Redis, S3, etc.), `HostingEnvironment` (AWS, Hetzner, Bare Metal, region, tier), and `NetworkAccess` (Public Internet vs VPN / Zero Trust + `vpn_gateway_name`).

However, operators and architects reviewing **critical applications** (`mission_critical` / `tier_1`) still face three gaps:
1. **No interactive visual topology**: `Ravner.Architecture.MermaidSerializer` only outputs static text snippets and omits modern M:N relations (`application_domains`, `application_repositories`, `application_dependencies`), ownership (`Brand`, `Project`, `PM`, `PO`), and live operational signals.
2. **Missing intermediate network/infrastructure components**: There is no governance entity for intermediate ingress or messaging infrastructure such as **Load Balancers**, **WAF / CDN**, **Reverse Proxies**, **VPN Gateways**, **Message Brokers (Kafka/RabbitMQ)**, or **Bastion hosts**.
3. **No critical-application readiness overview**: Critical applications cannot be quickly filtered into a topology-first view with automated governance gap indicators (missing docs/runbooks, missing repositories, missing PO/PM, or unmonitored domains).

## Decision

We will introduce an interactive, self-hosted **Application Topology Graph** and a lightweight `InfrastructureNode` governance resource, respecting Ravner's Stop Line:

1. **Infrastructure Node Resource (`Ravner.Inventory.InfrastructureNode`)**:
   - Add an Ash governance resource (`AshPaperTrail` + `VersionActor` + `Ash.Policy.Authorizer`) representing intermediate infrastructure components attached to an `Application` (and optionally a `HostingEnvironment`):
     - `node_type`: `load_balancer`, `waf_cdn`, `reverse_proxy`, `vpn_gateway`, `message_broker`, `cache_cluster`, `bastion`, `other`
     - `role`: `ingress`, `egress`, `internal`, `security`, `messaging`
     - `name`, `slug`, `provider`, `endpoint`, `notes`, `application_id`, `hosting_environment_id`.
   - Manage nodes directly from `OwnershipLive.ApplicationShow`.

2. **Canonical Topology Graph Builder & Multi-Format Export (`Ravner.Architecture.TopologyGraph` + `D2Serializer` + upgraded `MermaidSerializer`)**:
   - Build a unified, deterministic graph payload (`nodes`, `edges`, `readiness_gaps`, `stats`) for any `Application` covering 5 toggleable layers:
     - `:governance` — Brand, Organization, Project, PM, PO
     - `:domains` — Mounted Domains (`mount_path`, `role`, live uptime status)
     - `:repositories` — Linked Repositories (role, live critical CVE / active secret counts)
     - `:infrastructure` — HostingEnvironment, NetworkAccess (VPN/Public), InfrastructureNodes (LB/WAF/CDN/Broker), Datastores
     - `:dependencies` — Upstream & Downstream Applications (`dependency_type`), External SaaS Services
   - Support 1-click export to **D2** (`Ravner.Architecture.D2Serializer`), **Mermaid** (updated `MermaidSerializer`), and client-side **SVG** for Confluence/runbook embedding.

3. **Interactive Self-Hosted Graph Canvas (Cytoscape.js + Dagre in `app.js`, Zero Extra Containers)**:
   - `Cytoscape.js` and `cytoscape-dagre` are pure client-side JavaScript libraries compiled by Phoenix's `esbuild` directly into `priv/static/assets/js/app.js` (zero separate containers, zero sidecars, zero external CDNs, no Docker/deployment changes).
   - Elixir computes the graph JSON (`nodes`, `edges`) in-process and delivers it to the browser via LiveView (`TopologyGraph` hook with `phx-update="ignore"`), where the browser renders the interactive canvas.
   - Provide **Topology Map** tab on `OwnershipLive.ApplicationShow` (`/ownership/applications/:id`) featuring:
     - Pan, Zoom, Fit-to-Screen, and hierarchical left-to-right (`LR`) / top-to-bottom (`TB`) layout toggle.
     - Layer visibility toggles (Governance, Domains, Repositories, Infrastructure, Dependencies).
     - Clickable node inspector sidebar with metadata, direct navigation links, and **Blast Radius** highlighting (upstream/downstream neighborhood).
     - Live operational overlays (active downtime, critical CVEs, agency custody, missing documentation).

4. **Critical Applications Focus & Readiness Gaps**:
   - Add a **Critical Only** (`mission_critical` + `tier_1`) quick filter and direct **Topology Map** links in `OwnershipLive.Landscape`.
   - Surface automated **Critical Readiness Gaps** in the Topology inspector for critical applications (e.g., undocumented, no linked repositories, missing PM/PO, or unmonitored domains).

## Consequences

### Positive
- Operators and architects can immediately understand how a critical application is wired — from Brand/PO/PM and Domains through CDN/WAF/LB/VPN into the Application, Datastores, Repositories, and Dependencies.
- Zero external SaaS/CDN dependencies: everything renders locally inside Phoenix LiveView with `app.js`.
- Export to D2, Mermaid, and SVG makes documentation in Confluence effortless and always in sync with the live inventory.

### Trade-offs & Guardrails
- `InfrastructureNode` uses Ash + `VersionActor` for full governance auditability, while live health/CVE enrichment uses lightweight read-only Ecto queries (no N+1).
- Client-side graph rendering must use `phx-update="ignore"` and push updates cleanly via `push_event/3` / `data-graph` attributes.
- All changes must pass `mix precommit` (Credo `--strict`, Boundary, Sobelow, ExUnit, Dialyzer).
