# Ash and Ecto Domain Boundaries

Ravner uses Ash for governance decisions and direct Ecto/Oban for high-volume
runtime work. The boundary is intentional and should be preserved when adding
features.

## Governance through Ash

These resources represent ownership, lifecycle, identity, or administrative
decisions:

- `Ravner.Accounts.UserResource`, `Ravner.Accounts.UserInviteResource`, and
  `Ravner.Accounts.ApiToken` (note: `Ravner.Accounts.User` remains the
  `phx.gen.auth` session/password struct and `Ravner.Accounts.UserToken` stays
  pure Ecto for high-churn auth session tokens)
- `Ravner.Domains.Domain` lifecycle and ownership actions
- `Ravner.Inventory` organizations, projects, people, roles, applications,
  and related governance joins

Ash actions carry the actor, enforce `Ash.Policy.Authorizer` policies, and
create AshPaperTrail versions where the change is compliance relevant. Context
modules remain the stable public facade for callers.

## Runtime through Ecto and Oban

Scanners, command execution, worker orchestration, uptime checks, discovered
URLs, DNS records, technology evidence, CVE cache lookups, auth session tokens,
and notification delivery stay on direct Ecto/Oban paths. These operations are
high-volume or external-I/O heavy and should not create one Ash changeset per
observation.

**Hybrid read-projection pattern**: `Ravner.Domains.DomainMetadata`,
`Ravner.Domains.DnsRecord`, `Ravner.Domains.TechEvidence`, and
`Ravner.Domains.DiscoveredUrl` are declared as `Ash.Resource` **strictly as
read projections** so `Domain` associations, tenant-scoped `ScopeReadCheck`
reads, and `AshAi` MCP tools work without duplicating schemas. Their writes
bypass Ash via `Repo.insert_all/3`, `Repo.delete_all/2`, and direct Ecto
changesets, and they intentionally do **not** enable `AshPaperTrail`.

Runtime writes may update scanner-maintained metadata, but they must not change
governance lifecycle or ownership fields through an unscoped Ecto update.

## Cross-domain rules

Relationships between `Domains`, `Inventory`, and `Accounts` are allowed for
read and authorization decisions. New write paths should cross the boundary
through a context facade and an explicit Ash action when the write changes
ownership, lifecycle, role, or audit history. Bulk ingestion may remain Ecto
when it only records technical evidence or scanner output.

When a new resource is introduced, decide its side of the boundary before
choosing its data layer, then add its actor and audit requirements to the
corresponding domain checklist.

## Compile-time enforcement (`Boundary`, since v0.19.0)

Architectural boundaries are enforced at compile time by the `:boundary`
compiler (configured before `Mix.compilers()` in `mix.exs`, see ADR 0009):

- **Leaf infrastructure (`top_level?: true, deps: []`)**: `Ravner.Repo`,
  `Ravner.SystemCommand`, `Ravner.Formatting`, `Ravner.Release`.
- **Isolated infrastructure**: `Ravner.ScanConfig` (`deps: [Ravner.Repo]`),
  `Ravner.DeliverySettings` (`deps: [Ravner.Repo]`), `Ravner.Mailer`
  (`deps: [Ravner.DeliverySettings]`).
- **Core domain (`Ravner`)**: depends on infrastructure boundaries; forbidden
  from referencing `RavnerWeb` (endpoint URL and `secret_key_base` are resolved
  via `config :ravner, :endpoint`). Exposes an **explicit `exports: [...]` list**
  so `Ravner.Workers.*`, `Ravner.Scans.SecurityRunner`, and internal scanner
  runners remain private to `Ravner`.
- **Web layer (`RavnerWeb`)**: compiler-forbidden from accessing `Ravner.Repo`,
  `Ravner.SystemCommand`, `Ravner.Workers.*`, `Ravner.TaskSupervisor`,
  `Ravner.ScanTaskSupervisor`, or `Ravner.Scans.SecurityRunner` directly.
  Administrative queries, CLI probes, scan enqueuing, and background task
  dispatch go through domain facades (`Ravner.Scans`, `Ravner.SecurityScans`,
  `Ravner.A11y`, `Ravner.Lighthouse`, `Ravner.Integrations.VCS`,
  `Ravner.Admin.SystemOps`, `Ravner.Accounts.DeliveryHierarchy`,
  `Ravner.Uptime.NotificationsAdmin`).

- **Governance execution (`Ravner.Governance.AshRunner`)**: all Ash writes and
  internal governance reads route through `AshRunner.execute/6`,
  `AshRunner.auth_opts/1`, and `AshRunner.list_versions/3` (pass `load: [:actor]`
  to resolve the acting user) with explicit actor propagation (zero
  `authorize?: false` policy bypasses in `lib/`).
- **Paper trail actors (`Ravner.Governance.VersionActor`)**: an `AshPaperTrail`
  mixin plus `Ash.Resource.Change` that stores the acting user in an `actor_id`
  column on the version table (no foreign key, so audit history survives user
  deletion) and renders a label through `VersionActor.label/1`. Adopted by
  `Ravner.Inventory.Application`; every other paper-trailed resource needs the
  mixin plus an `actor_id` migration before its history can show the actor.
- **Modular context facades**: `Ravner.Domains` (`Query`, `BulkImport`),
  `Ravner.Inventory` (`Repositories`, `Architecture`), and `Ravner.Accounts`
  (`Invites`, `ApiTokens`) expose stable public facades via `defdelegate`, while
  external vulnerability scanners implement `@behaviour Ravner.Scans.VulnerabilityScanner`.

Remaining web-layer HEEx template modularization (hand-rolled overlays) and
typography token adoption are tracked in `beads` (`ravner-base-059`,
`ravner-base-pay`).
