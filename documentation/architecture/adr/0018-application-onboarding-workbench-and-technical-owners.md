# 18. Full-Page Application Onboarding Workbench & Technical Owners

Date: 2026-12-07

## Status
Accepted (Implementation on `feature/application-form-and-technical-owners`)

## Context
Creating and governing Applications in Ravner had two structural gaps:

1. **Cramped prototype-style creation modal**:
   - Registering an application in `OwnershipLive.Landscape` and `OwnershipLive.ProjectShow` opened a narrow `:md` modal (`LandscapeModals.create_app_modal`) with unstyled inputs, missing half of the application governance fields (`lifecycle_state`, `code_custody`, `custody_notes`, `documentation_status`, `network_access_id`, `notes`), and no way to attach existing **Repositories** or **Domains** during creation.
   - Operators had to create a bare shell and then navigate across multiple tabs to connect repositories, domains, and infrastructure.
2. **Missing Technical Ownership on Applications and Repositories**:
   - While Projects have PM/PO roles (`project_roles`), neither `Ravner.Inventory.Application` nor `Ravner.Inventory.ProjectRepository` recorded an explicit **Technical Owner / Maintainer** (`Ravner.Inventory.Person`).
   - During incidents (secret leaks, critical CVEs, downtime), operators could not immediately see which engineer or agency lead owned a specific application or code repository, nor reach them via their `Person` contact details (`email`, `phone`, `teams_handle`, `slack_handle`, `telegram_handle`).

## Decision

1. **Technical Ownership on `Application` and `ProjectRepository` (`Person` Single Source of Truth)**:
   - Add `technical_owner_id` and optional `backup_contact_id` (`references(:people, on_delete: :nilify_all)`) to `applications` and `Ravner.Inventory.Application` (audited via `AshPaperTrail` + `VersionActor`).
   - Add `technical_owner_id` (`references(:people, on_delete: :nilify_all)`) to `project_repositories` and `Ravner.Inventory.ProjectRepository`.
   - Expose technical owners in `Ravner.Architecture.TopologyGraph` (Application & Repository node details + Readiness Gap check when `technical_owner_id` is nil) and include `technical_owner` in `Ravner.Notifications.AudienceResolver` for security/code alerts.

2. **Full-Page Application Creation & Editing Workbench (`RavnerWeb.OwnershipLive.ApplicationForm`)**:
   - Replace the cramped modal with dedicated routes behind `:require_editor`:
     - `/ownership/applications/new` (supports `?project_id=` prefill)
     - `/ownership/applications/:id/edit`
   - 2-column layout (`lg:grid-cols-[1fr_320px]`):
     - **Left column (5 structured sections)**:
       1. *Identity & Classification*: Name + live slug preview, Application Type, Lifecycle State, Criticality selector cards with SLA hints, Description.
       2. *Ownership & Technical Contacts*: Project, Primary Technical Owner (`Person`), Backup Technical Contact (`Person`), Code Custody (`internal`, `agency`, `hybrid`, `vendor`) + Custody Notes.
       3. *Infrastructure & Documentation*: Hosting Environment, Network Access, Documentation Status, Notes.
       4. *Repositories & Domains Wiring*: searchable multi-select of existing Repositories (plus inline quick-add of a new repository URL on the spot) and searchable multi-select of existing Domains.
       5. *Enterprise Architecture (ArchiMate)*: Value Streams and Business Capabilities.
     - **Right column (sticky Governance Readiness & Summary sidebar)**: live card preview, Readiness Checklist (*Project*, *Technical Owner*, *Hosting*, *Code Custody*, *Repos/Domains*), and Save/Cancel actions.

3. **Technical Contacts Display on `ApplicationShow` & Repository Management**:
   - Show a dedicated **Technical Contacts** panel on `ApplicationShow` displaying Primary Technical Owner and Backup Contact with direct links to `Person` and ChatOps/email/phone details.
   - Allow viewing and assigning `technical_owner_id` on repositories in `ProjectShow` and `ApplicationShow`.

## Consequences
- Application onboarding becomes a single, cohesive, enterprise-grade workflow instead of a bare modal + 4 follow-up tabs.
- Every Application and Repository can be traced to a real `Person` with email, phone, Teams, Slack, and Telegram contact details without duplicating contact strings.
- Zero Unicode emoji: all visual indicators use crisp line-art Heroicons (`<.icon name="hero-..." />`).
