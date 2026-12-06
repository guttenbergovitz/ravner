# 9. Unified DX Quality Gates, Compile-Time Boundaries, and Modular Consolidation

Date: 2026-12-06

## Status
Accepted (Phase 1 Implemented in v0.19.0–v0.19.1; Phase 2 Tracked in Beads)

## Context
By `v0.18.3`, Ravner had grown to ~72k LOC (`30.3k` in `lib/ravner`, `41.5k` in `lib/ravner_web`) across 28 Ash resources, 6 scanner engines, and 600+ ExUnit tests. While the hybrid "Stop Line" architecture (Ash governance vs. pure Ecto/Oban runtime) was documented in `GEMINI.md` and `documentation/architecture/domain-boundaries.md`, several structural and DX gaps had accumulated:

1. **Unenforced Quality & Security Gates**: `credo` and `dialyxir` were present in `mix.exs` without project configuration or CI enforcement, `sobelow` and `mix_audit` were absent, and `mix precommit` only checked formatting and tests.
2. **Test Database Leak Risk**: `config/config.exs` loaded `.env` in both `:dev` and `:test`, allowing a remote `DB_HOSTNAME` from local `.env` to leak into test runs.
3. **Weak Encryption in `DeliverySettings`**: Secrets in `delivery_settings` were encrypted with unauthenticated `:aes_256_ctr` and a static all-zero IV (`<<0::128>>`).
4. **Conventional-Only Boundaries**: `RavnerWeb` directly called `Ravner.Repo` and `Ravner.SystemCommand` in 11 modules, and `Ravner` had a compile-time cycle back to `RavnerWeb.Endpoint`.
5. **Remaining Architectural Debt (v0.19.1 Audit)**:
   - Unsafe `String.to_existing_atom/1` calls on user-supplied LiveView/controller params.
   - `Ravner` boundary still uses `exports: :all`, allowing `RavnerWeb` to directly invoke `Ravner.Workers.*` and `Task.Supervisor.start_child/2`.
   - Split-brain Ecto/Ash models in `Ravner.Accounts` (`User`/`UserResource`, `UserToken`/`UserTokenResource`, `UserInvite`/`UserInviteResource`) and `use Ash.Resource` ceremony on 4 high-volume runtime ingestion tables (`DiscoveredUrl`, `TechEvidence`, `DnsRecord`, `DomainMetadata`).
   - Duplicated `execute_ash_action/5` + `fallback_changeset` boilerplate and 71× `authorize?: false` calls across `Inventory` and `Domains`.
   - Oversized god modules (`domains.ex` 1,588 LOC, `inventory.ex` 1,428 LOC, `accounts.ex` 1,166 LOC, `security_runner.ex` 1,039 LOC) and HEEx templates (`project_show`, `application_show`, `repositories`, `dashboard`), plus hardcoded scanner dispatch instead of a `@behaviour`.

---

## Decision

### Phase 1 — Unified DX, Security Hardening & Compile-Time Boundaries (Implemented in `v0.19.0`–`v0.19.1`)
1. **Six-Gate `mix precommit` & GitHub Actions CI**:
   - Enforce `compile --warnings-as-errors` (with `:boundary`), `format --check-formatted`, `credo` (`CyclomaticComplexity: 15`, `Nesting: 3`, `FunctionArity: 8`), `sobelow --config` (`exit: "medium"`), `test`, and `dialyzer` (0 errors, 0 ignores) identically locally and in `.github/workflows/ci.yml`, plus blocking `mix hex.audit` and `mix deps.audit`.
2. **Fail-Closed Test Database Isolation**:
   - Load `.env` only when `config_env() == :dev`; require `TEST_DATABASE_URL` to target localhost in `config/test.exs` unless `ALLOW_REMOTE_TEST_DB=1` is set explicitly.
3. **Authenticated Encryption & Web Hardening**:
   - Upgrade `Ravner.DeliverySettings` to versioned `RVN1` AES-256-GCM envelopes (12-byte random nonce, 16-byte tag, AAD, domain-separated SHA-256 key) with backward-compatible CTR read fallback.
   - Enforce explicit `Content-Security-Policy` headers on `:browser` and `:admin_api_docs`, `:protect_from_forgery` on `:admin_api_docs`, and `send_download/3` in `SbomController`.
4. **Compile-Time Boundaries (`{:boundary, "~> 0.10", runtime: false}`)**:
   - Register `:boundary` before `Mix.compilers()` in `mix.exs`.
   - Define `top_level?: true` boundaries for `Ravner.Repo`, `Ravner.SystemCommand`, `Ravner.Formatting`, `Ravner.ScanConfig`, `Ravner.DeliverySettings`, `Ravner.Mailer`, `Ravner.Application`, and `Ravner.Release`.
   - Break the `Ravner -> RavnerWeb.Endpoint` cycle via `config :ravner, :endpoint`.
   - Forbid `RavnerWeb` from accessing `Ravner.Repo` and `Ravner.SystemCommand` directly; route administrative queries and CLI probes through `Ravner.Admin.SystemOps`, `Ravner.Accounts.DeliveryHierarchy`, and `Ravner.Uptime.NotificationsAdmin`.

### Phase 2 — Modular Consolidation & Stop Line Cleanup (Tracked in `beads` under `ravner-base`)
All Phase 2 changes must preserve 100% public API compatibility (via `defdelegate` facades where modules are split) and pass the full 6-gate `mix precommit` suite with zero functional regressions:

1. **P1 — Safe Parameter Allowlists (`ravner-base-h1f`)**: Replace `String.to_existing_atom/1` on user input with explicit allowlist maps and add regression tests for invalid params.
2. **P1 — Explicit `Ravner` Boundary Exports (`ravner-base-94y`)**: Replace `exports: :all` on `Ravner` with an explicit export list, hiding `Ravner.Workers.*`, `Task.Supervisor` orchestration, and internal scanner runners behind context facade functions.
3. **P1 — Stop Line Consolidation (`ravner-base-e03`)**: Verify JSON:API/MCP usage of `DiscoveredUrl`, `TechEvidence`, `DnsRecord`, and `DomainMetadata` and move pure runtime ingestion tables back to `Ecto.Schema`; resolve the Ecto/Ash split-brain in `Ravner.Accounts`.
4. **P2 — Shared `AshRunner` & Explicit Actors (`ravner-base-k2k`)**: Extract `Ravner.Governance.AshRunner` to deduplicate `execute_ash_action/5` and replace `authorize?: false` bypasses with explicit actors or documented system actors.
5. **P2 — Domain Decomposition & Scanner `@behaviour` (`ravner-base-h58`)**: Split `Domains`, `Inventory`, `Accounts`, and `SecurityRunner` into cohesive submodules behind stable `defdelegate` facades and introduce `@behaviour Ravner.Scans.VulnerabilityScanner` for pluggable scanner engines.
6. **P2 — Web Template Modularization & Streams (`ravner-base-fw1`)**: Extract functional components from the largest HEEx templates (`project_show`, `application_show`, `repositories`, `dashboard`) and adopt LiveView `stream/3` for large collections.
7. **P3 — Shared VCS/Error Utilities (`ravner-base-kyx`)**: Deduplicate VCS HTTP client/error handling into `Ravner.Integrations.VCS.Http`, unify `format_errors/1` into `Ravner.ChangesetErrors`, and narrow broad `rescue _ ->` blocks.

---

## Consequences

### Positive
- **Zero-Regression Safety Net**: Every architectural refactor is guarded by compile-time `:boundary`, strict Credo (`15/3/8`), Sobelow, Dialyzer (0 warnings), Hex security audits, and 622+ ExUnit tests.
- **Extensibility & Clean Backports**: Smaller, cohesive domain submodules and behaviour-driven scanner/VCS adapters reduce merge conflicts when backporting base improvements to downstream client profiles (`ravner-erbacher`).
- **True Compile-Time Architecture**: The Stop Line is enforced by the Elixir compiler rather than documentation alone.

### Constraining
- New cross-boundary references must be explicitly declared in `use Boundary` declarations.
- New functions must stay within Credo complexity (`<= 15`), nesting (`<= 3`), and arity (`<= 8`) limits and pass Dialyzer cleanly.
