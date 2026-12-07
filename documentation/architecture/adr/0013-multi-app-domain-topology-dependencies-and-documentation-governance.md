# 13. Multi-App Domain Topology, Application Dependencies, Code Custody & Documentation Governance

Date: 2026-12-07

## Status
Accepted (Implementation on `feature/application-topology-and-documentation`)

## Context
Building on ADR 0012 (M:N `application_repositories`), real-world enterprise web topologies in Ravner exhibit four additional patterns that the single `domains.application_id` column and current `Application` metadata cannot express cleanly:

1. **Multiple applications serving one domain (path-based routing, hybrid CMS/commerce, embedded WebComponents)**:
   - A single domain (e.g., `brand.example.com`) frequently routes `/` to a CMS (Payload), `/shop` to headless Magento, `/api` to a separate backend, and embeds WebComponents (e.g., `storelocator`) from another repository. A single `domains.application_id` FK cannot model this.
2. **Internal application-to-application dependencies (upstream/downstream blast radius)**:
   - `Application` supports `ExternalService` links (SaaS vendors like Stripe/Fivetran), but cannot link internal applications such as a headless storefront depending on a headless Magento instance or an ETL pipeline (`pim-plug`) feeding multiple storefronts.
3. **Agency-held applications without internal Git repositories & documentation tracking**:
   - Some applications are maintained by external agencies (no repository in Ravner's VCS integrations) and/or lack documentation, while documented applications need multiple reference links (Confluence pages, runbooks, architecture diagrams, API specs).
4. **Repository & Application linking UX friction**:
   - `ApplicationModals.link_repository_modal/1` lacks search, project context, and repository `role` selection (`frontend`, `backend`, `infra`, `webcomponent`, `library`).
   - `AdminLive.Repositories` does not allow linking an `Application` at repository creation time.
   - `DomainLive.Show` needs bidirectional access to serving applications, their mount paths, upstream dependencies, and documentation links without duplicating full application edit forms.

## Decision

We will extend the Inventory governance model and Synergy UI in four coordinated slices:

1. **Many-to-Many `Application ↔ Domain` (`application_domains`)**:
   - Add `application_domains` (`application_id`, `domain_id`, `mount_path` default `"/"`, `role` default `"primary"` in `["primary", "path_proxy", "webcomponent", "api", "other"]`, unique index on `[:application_id, :domain_id, :mount_path]`) and Ash resource `Ravner.Inventory.ApplicationDomain` with `Ash.Policy.Authorizer`.
   - Backfill all existing non-nil `domains.application_id` rows into `application_domains` (`mount_path: "/"`, `role: "primary"`).
   - Update `Inventory.resolve_repositories_for_domain/1` and `Inventory.list_affected_domain_ids_for_repository/1` to traverse `application_domains` (all applications serving a domain, not just a single `domain.application_id`).

2. **Application-to-Application Dependencies (`application_dependencies`)**:
   - Add `application_dependencies` (`source_application_id`, `target_application_id`, `dependency_type` in `["headless_backend", "etl_datasource", "api", "webcomponent", "auth", "event_stream", "other"]`, optional `notes`, unique index on `[:source_application_id, :target_application_id, :dependency_type]`, check constraint preventing self-dependency) and Ash resource `Ravner.Inventory.ApplicationDependency`.
   - Expose bidirectional views: **Depends on (Upstream)** and **Used by (Downstream / Blast Radius)**.

3. **Code Custody & Multi-Link Documentation Governance**:
   - Add `code_custody` (`:internal | :agency | :vendor | :unknown`, default `:internal`), `custody_notes` (optional agency/vendor name), and `documentation_status` (`:documented | :partial | :undocumented`, default `:undocumented`) to `Ravner.Inventory.Application` (audited via `VersionActor`).
   - Add `application_documentation_links` (`application_id`, `title`, `url`, `kind` in `["confluence", "runbook", "architecture", "api_docs", "design", "other"]`) and Ash resource `Ravner.Inventory.ApplicationDocumentationLink`.

4. **Cohesive UX/UI Across `ApplicationShow`, `DomainShow`, `AdminLive.Repositories`, and `Digital Landscape`**:
   - **`ApplicationShow`** (avoiding tab proliferation):
     - Header badges for `code_custody` and `documentation_status`.
     - **Overview** integrates the **Documentation & Links** section (`+ Add Link`, status selector) without adding an extra tab.
     - **Domains** displays `mount_path` and `role`, with search + path/role inputs in the attach modal.
     - **Repositories** modal gains live search, same-project prioritization, and `role` selection (`primary`, `frontend`, `backend`, `infra`, `webcomponent`, `library`), plus an agency-aware empty state when `code_custody == :agency`.
     - Merge **External Services** and **Application Dependencies** into a single **Dependencies & Integrations** tab (*Depends on*, *Used by*, *External SaaS*).
   - **`DomainShow`** (bidirectional domain-first access):
     - Governance tab renders a **Serving Applications** card listing every attached `Application` with `mount_path`, `role`, `code_custody`, `documentation_status`, clickable documentation links (e.g. Confluence/Runbook), upstream dependencies, and `+ Attach Application` / `Detach` controls for editors/admins.
     - `VcsPanel` labels inherited repositories with `App: <name> • <role>` across all serving applications.
   - **`AdminLive.Repositories` & `Digital Landscape`**:
     - Allow selecting an optional `Application` + `role` when adding/linking a repository in `/admin/repositories`.
     - Add `Undocumented` and `Internal without repo` filters in `Digital Landscape`.

## Consequences

### Positive
- Accurately models hybrid CMS + headless commerce + WebComponent domains, shared ETL pipelines (`pim-plug`), Terraform/IaC repos (`role: "infra"`), and agency-held apps without Git access.
- Domain-first workflows (`/domains/:id`) immediately surface serving apps, mount paths, Confluence links, upstream dependencies, and aggregated repository security findings.
- Keeps `ApplicationShow` tab count compact and scannable while significantly improving repository/domain picker ergonomics.

### Trade-offs & Guardrails
- `domains.application_id` is retained temporarily as a backfilled compatibility column (synced on primary `/` attach or deprecated in a later cleanup) so existing queries/exports never break during rollout.
- All new Ash resources enforce `Ash.Policy.Authorizer` (`ScopeReadCheck` reads, `:admin`/`:editor` writes) and pass full `mix precommit`.
