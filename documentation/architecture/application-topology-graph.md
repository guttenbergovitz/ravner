# Interactive Application Topology Graph

This document describes the architecture and user workflow for Ravner's interactive Application Topology Map (introduced in [ADR 0015](adr/0015-interactive-application-topology-graph-and-infrastructure-nodes.md)).

## Visual Layers

The topology graph for an `Application` is organized into five toggleable layers:

1. **Governance & Ownership**: `Brand` → `Organization` → `Project` + **Project Manager (PM)** & **Product Owner (PO)**.
2. **Domains & Ingress**: Mounted `ApplicationDomain` entries (`mount_path`, `role`) with live uptime indicators.
3. **Infrastructure**: `NetworkAccess` (Public Internet / VPN Gateway), `InfrastructureNode` (Load Balancer, WAF/CDN, Reverse Proxy, Message Broker, Bastion), `HostingEnvironment`, and `Datastore` (PostgreSQL, Redis, S3, etc.).
4. **Repositories**: Linked `ApplicationRepository` entries with live critical CVE and active secret counts.
5. **Dependencies & External SaaS**: Upstream/downstream `ApplicationDependency` links and `ExternalService` integrations.

## Interactive Capabilities

- **Pan & Zoom**: Mouse-wheel zoom, drag-to-pan, *Fit to Screen*, and *LR / TB* orientation toggle.
- **Node Inspector & Blast Radius**: Selecting any node displays its metadata, direct link to its Ravner detail view, and highlights connected upstream/downstream neighbors.
- **Exports**: One-click export to **D2**, **Mermaid**, and **SVG** for pasting into Confluence or architectural runbooks.
- **Critical Readiness Checks**: For `mission_critical` and `tier_1` applications, the inspector surfaces actionable governance gaps (missing documentation, no linked repositories, missing PM/PO, or domains without uptime monitoring).
