# 25. Enterprise MCP API Token Authentication & Expanded Governance Tools

Date: 2026-12-08

## Status
Accepted (Implementation on `feature/v0.35-enterprise-mcp-tokens-and-governance-tools`)

## Context
Ravner exposes a Model Context Protocol (MCP) server at `/mcp` via `AshAi.Mcp.Router` (ADR 0005). However, production authentication in `RavnerWeb.Plugs.RequireMcpAuth` previously only accepted:
1. A single global `RAVNER_MCP_API_KEY` environment variable (granting `:admin` privileges), or
2. A raw user browser session token.

In enterprise deployments where teams connect AI assistants (Claude Code, Cursor, Windsurf) to Ravner, operators need:
- Admin-managed, revocable, expiring tokens issued via `/admin/api-tokens` without requiring `RAVNER_MCP_API_KEY` in environment variables.
- Strict **least-privilege read-only (`:viewer`)** access by default, enforced by Ash policies.
- **Source IP / CIDR perimeter** (`allowed_ips`) and **path pattern scoping** (`allowed_paths`, e.g., `POST /mcp`, `GET /mcp`) so MCP tokens cannot access other API routes or originate from unauthorized networks.
- Read-only MCP tool coverage for the governance resources introduced in `v0.22–v0.34` (`Application`, `ProjectRepository`, `RiskException`).

## Decision

1. **Integrate `Ravner.Accounts.ApiToken` into `RequireMcpAuth` (`ravner-base-zhs`)**:
   - Accept Enterprise API Tokens (`rvn_...`) via `Authorization: Bearer`, `X-API-Key`, `X-MCP-Token`, or `Basic` auth in `RavnerWeb.Plugs.RequireMcpAuth`.
   - Enforce `RequireApiAuth.allowed_ip?/2`, `RequireApiAuth.allowed_path?/3`, expiry, and revocation (`Accounts.verify_api_token/1`), touch `last_used_at` asynchronously, and build a scoped `%Ravner.Accounts.User{}` actor carrying the token's assigned role (`:viewer`, `:editor`, or `:admin`) so Ash policies and `AshPaperTrail` apply identically to UI requests.
   - Keep `RAVNER_MCP_API_KEY` as an optional fallback; when unset in production, `/mcp` still strictly requires a valid API token or user session token.

2. **Admin "Claude / MCP (Read-Only)" Preset in `/admin/api-tokens` (`ravner-base-abt`)**:
   - Add a 1-click preset button (`Claude / MCP Read-Only`) in the Create API Token modal pre-filling `role: "viewer"` and `allowed_paths: "POST /mcp\nGET /mcp"` with sensible defaults.
   - When a generated token includes `/mcp` in its `allowed_paths`, display a copyable `claude mcp add --transport http ...` snippet inside the one-time secret modal.

3. **Expanded Read-Only Governance MCP Tool Catalog (`ravner-base-1m5`)**:
   - Expose `list_applications`, `get_application`, and `list_repositories` on `Ravner.Inventory.AshDomain`.
   - Add `AshAi` extension to `Ravner.Governance.AshDomain` and expose `list_risk_exceptions` on `Ravner.Governance.RiskException` (read-only).

## Consequences
- Top-level admins can mint, scope by IP/CIDR + `/mcp`, and revoke read-only Claude MCP tokens directly from `/admin/api-tokens` with zero ENV changes.
- AI assistants gain read-only visibility into Applications (criticality, technical owner, code custody, documentation status), Repositories, and Risk Exceptions while strictly respecting Ash policies and the Stop Line.
