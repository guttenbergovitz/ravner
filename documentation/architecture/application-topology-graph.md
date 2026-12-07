# Interactive Application Topology Graph

This document describes the architecture and user workflow for Ravner's interactive Application Topology Map (introduced in [ADR 0015](adr/0015-interactive-application-topology-graph-and-infrastructure-nodes.md)).

## Visual Layers

The topology graph for an `Application` is organized into five toggleable layers:

1. **Governance & Ownership**: `Brand` → `Organization` → `Project` + **Project Manager (PM)** & **Product Owner (PO)**.
2. **Domains & Ingress**: Mounted `ApplicationDomain` entries (`mount_path`, `role`) with live uptime indicators.
3. **Infrastructure**: `NetworkAccess` (Public Internet / VPN Gateway), `InfrastructureNode` (Load Balancer, WAF/CDN, Reverse Proxy, Message Broker, Bastion), `HostingEnvironment`, and `Datastore` (PostgreSQL, Redis, S3, etc.).
4. **Repositories**: Linked `ApplicationRepository` entries with live critical CVE and active secret counts.
5. **Dependencies & External SaaS**: Upstream/downstream `ApplicationDependency` links and `ExternalService` integrations.

## Runtime & Deployment Model (Zero Extra Containers)

The topology graph runs **100% inside the existing Elixir/Phoenix application** with no additional containers, sidecars, or external CDNs:

- **Backend (Elixir)**: `Ravner.Architecture.TopologyGraph` builds a deterministic `{nodes, edges, readiness_gaps}` JSON payload from PostgreSQL.
- **Frontend (Browser)**: `cytoscape` and `cytoscape-dagre` are pure client-side JavaScript libraries bundled by `esbuild` into `priv/static/assets/js/app.js` and mounted via the `TopologyGraph` Phoenix LiveView hook (`phx-update="ignore"`).

## Phased Rollout Plan

1. **Topology 1 (`ravner-base-2rm`)**: Add `Ravner.Inventory.InfrastructureNode` Ash resource (`AshPaperTrail` + `VersionActor` + policies) for Load Balancers, WAF/CDN, Reverse Proxies, VPN Gateways, Message Brokers, and Bastions + management UI on `ApplicationShow`.
2. **Topology 2 (`ravner-base-7uv`)**: Implement `Ravner.Architecture.TopologyGraph` (5 layers + live uptime/CVE signals + readiness gaps), `D2Serializer`, and upgraded `MermaidSerializer`.
3. **Topology 3 (`ravner-base-8cx`)**: Bundle `cytoscape` + `cytoscape-dagre` in `app.js` with `TopologyGraph` hook and add the interactive **Topology Map** tab on `ApplicationShow` (Pan/Zoom, layer toggles, node inspector, Blast Radius, D2/Mermaid/SVG export).
4. **Topology 4 (`ravner-base-7ds`)**: Add **Critical Only** (`mission_critical` + `tier_1`) filter and direct **Topology Map** links in `OwnershipLive.Landscape`, plus **Critical Readiness Gaps** in the topology inspector.

## Interactive Capabilities

- **Pan & Zoom**: Mouse-wheel zoom, drag-to-pan, *Fit to Screen*, and *LR / TB* orientation toggle.
- **Node Inspector & Blast Radius**: Selecting any node displays its metadata, direct link to its Ravner detail view, and highlights connected upstream/downstream neighbors.
- **Exports**: One-click export to **D2**, **Mermaid**, and **SVG** for pasting into Confluence or architectural runbooks.
- **Critical Readiness Checks**: For `mission_critical` and `tier_1` applications, the inspector surfaces actionable governance gaps (missing documentation, no linked repositories, missing PM/PO, or domains without uptime monitoring).
