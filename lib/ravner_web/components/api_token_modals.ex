defmodule RavnerWeb.Components.ApiTokenModals do
  @moduledoc """
    Overlays for the admin API tokens view, built on `<.synergy_modal>`.
  """
  use RavnerWeb, :html

  @doc """
    Form used to generate a new API token.
  """
  attr :show_create_modal, :boolean, required: true
  attr :form, :map, default: %{}

  def create_token_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@show_create_modal}
      id="api-token-create-modal"
      show={true}
      title="Generate New API Token"
      on_close="close_create_modal"
      size={:md}
    >
      <div class="mb-4 flex items-center justify-between gap-2 px-3 py-2 bg-(--surface-muted) border border-(--border) rounded-md">
        <span class="text-2xs text-(--muted)">Quick preset:</span>
        <button
          id="btn-preset-claude-mcp"
          type="button"
          phx-click="apply_mcp_preset"
          class="text-xs font-mono px-2.5 py-1 border border-(--info) bg-(--info-soft) text-(--info) hover:bg-(--info-soft) rounded-md transition-colors cursor-pointer"
        >
          Claude / MCP (Read-Only)
        </button>
      </div>

      <form id="api-token-form" phx-submit="save_token" class="space-y-4">
        <div>
          <label class="block text-xs font-medium text-(--text) mb-1">
            Token Name / Application <span class="text-(--danger)">*</span>
          </label>
          <input
            type="text"
            name="token[name]"
            value={@form["name"]}
            required
            placeholder="e.g. Claude MCP (Read-Only), GitHub Actions CI, Prometheus Metrics"
            class="w-full px-3 py-2 text-xs border border-(--border) rounded-md bg-transparent text-(--text-strong) focus:outline-none focus:border-(--info)"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs font-medium text-(--text) mb-1">
              Access Role <span class="text-(--muted)">(Least Privilege)</span>
            </label>
            <select
              name="token[role]"
              class="w-full px-3 py-2 text-xs border border-(--border) rounded-md bg-transparent text-(--text-strong) focus:outline-none focus:border-(--info)"
            >
              <option value="viewer" selected={(@form["role"] || "viewer") == "viewer"}>
                Viewer (Read-Only queries, Recommended)
              </option>
              <option value="editor" selected={@form["role"] == "editor"}>
                Editor (Read & Write Applications/Domains)
              </option>
              <option value="admin" selected={@form["role"] == "admin"}>
                Admin (Full Administrative access)
              </option>
            </select>
          </div>

          <div>
            <label class="block text-xs font-medium text-(--text) mb-1">
              Expiration Period
            </label>
            <select
              name="token[expiry_preset]"
              class="w-full px-3 py-2 text-xs border border-(--border) rounded-md bg-transparent text-(--text-strong) focus:outline-none focus:border-(--info)"
            >
              <option value="30" selected={@form["expiry_preset"] == "30"}>30 days</option>
              <option value="90" selected={(@form["expiry_preset"] || "90") == "90"}>
                90 days (Recommended)
              </option>
              <option value="365" selected={@form["expiry_preset"] == "365"}>1 year</option>
              <option value="never" selected={@form["expiry_preset"] == "never"}>
                No expiration (Never)
              </option>
            </select>
          </div>
        </div>

        <div>
          <label class="block text-xs font-medium text-(--text) mb-1">
            Allowed Source IPs / CIDR
            <span class="text-(--muted) font-normal">(Optional, one per line)</span>
          </label>
          <textarea
            name="token[allowed_ips]"
            rows="2"
            placeholder="192.168.1.100&#10;10.0.0.0/8"
            class="w-full px-3 py-2 text-xs font-mono border border-(--border) rounded-md bg-transparent text-(--text-strong) focus:outline-none focus:border-(--info)"
          >{@form["allowed_ips"]}</textarea>
          <p class="text-2xs text-(--muted) mt-1">
            Leave empty to allow requests from any IP address.
          </p>
        </div>

        <div>
          <label class="block text-xs font-medium text-(--text) mb-1">
            Allowed Request URL Patterns
            <span class="text-(--muted) font-normal">(One per line)</span>
          </label>
          <textarea
            name="token[allowed_paths]"
            rows="3"
            class="w-full px-3 py-2 text-xs font-mono border border-(--border) rounded-md bg-transparent text-(--text-strong) focus:outline-none focus:border-(--info)"
          >{@form["allowed_paths"] || "GET /api/v1/*"}</textarea>
          <p class="text-2xs text-(--muted) mt-1">
            Supports methods and wildcards, e.g. <code class="text-(--info)">POST /mcp</code>, <code class="text-(--info)">GET /api/v1/applications*</code>.
          </p>
        </div>

        <div class="pt-4 border-t border-(--border) flex items-center justify-end gap-3">
          <button
            type="button"
            phx-click="close_create_modal"
            class="px-4 py-2 text-xs text-(--text) hover:text-(--text-strong) transition-colors"
          >
            Cancel
          </button>
          <button
            id="submit-create-token"
            type="submit"
            class="px-4 py-2 text-xs font-medium bg-(--info-soft) hover:bg-(--info-soft) text-(--on-accent) rounded-md shadow-xs transition-colors"
          >
            Generate Token
          </button>
        </div>
      </form>
    </.synergy_modal>
    """
  end

  @doc """
    Displays a freshly generated API token secret (once).
  """
  attr :show_secret_modal, :boolean, required: true
  attr :generated_secret, :string, default: nil
  attr :is_mcp?, :boolean, default: false
  attr :mcp_endpoint_url, :string, default: nil

  def generated_secret_modal(assigns) do
    ~H"""
    <.synergy_modal
      :if={@show_secret_modal}
      id="api-token-secret-modal"
      show={true}
      title="API Token Generated"
      subtitle="Copy this secret now. It will not be shown again."
      on_close="close_secret_modal"
      size={:md}
    >
      <div class="my-4 p-3.5 bg-(--surface-muted) rounded-md border border-(--border)">
        <label class="block text-xs font-mono text-(--muted) mb-1">
          Your API Secret Token
        </label>
        <div class="flex items-center justify-between gap-2">
          <code
            id="generated-token-value"
            class="text-xs font-mono break-all text-(--text-strong) selection:bg-(--info-soft)"
          >
            {@generated_secret}
          </code>
        </div>
      </div>

      <div
        :if={@is_mcp? and @mcp_endpoint_url}
        id="mcp-claude-cli-snippet"
        class="my-4 p-3.5 bg-(--info-soft) rounded-md border border-(--info) space-y-3"
      >
        <div>
          <label class="block text-xs font-mono text-(--info) mb-1">
            Connect Claude Code (HTTP MCP)
          </label>
          <code class="block text-2xs font-mono break-all text-(--text) select-all">
            claude mcp add --transport http ravner {@mcp_endpoint_url} --header "Authorization: Bearer {@generated_secret}"
          </code>
        </div>
        <div class="pt-2 border-t border-(--info)">
          <label class="block text-xs font-mono text-(--info) mb-1">
            Connect Claude Desktop (via mcp-remote)
          </label>
          <code class="block text-2xs font-mono break-all text-(--text) select-all">
            npx -y mcp-remote {@mcp_endpoint_url} --header "Authorization: Bearer {@generated_secret}"
          </code>
        </div>
      </div>

      <div class="p-3 bg-(--warning-soft) border border-(--warning) rounded-md text-(--warning) text-xs">
        <.icon name="hero-exclamation-triangle" class="w-4 h-4 inline mr-1 text-(--warning)" />
        For security reasons, Ravner only stores a one-way cryptographic SHA-256 hash. You must store this token in your password manager or CI secrets immediately.
      </div>
      <:footer>
        <button
          id="btn-confirm-token-copied"
          type="button"
          phx-click="close_secret_modal"
          class="px-4 py-2 text-xs font-medium bg-(--surface) hover:bg-(--surface-muted) text-(--on-accent) rounded-md transition-colors"
        >
          Done, I have copied it
        </button>
      </:footer>
    </.synergy_modal>
    """
  end
end
