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
      <div class="mb-4 flex items-center justify-between gap-2 px-3 py-2 bg-neutral-50 dark:bg-neutral-800/70 border border-neutral-200 dark:border-neutral-700 rounded-md">
        <span class="text-2xs text-neutral-500">Quick preset:</span>
        <button
          id="btn-preset-claude-mcp"
          type="button"
          phx-click="apply_mcp_preset"
          class="text-3xs font-mono uppercase px-2.5 py-1 border border-indigo-300 bg-indigo-50 text-indigo-700 hover:bg-indigo-100 rounded transition-colors cursor-pointer dark:border-indigo-700 dark:bg-indigo-950/50 dark:text-indigo-200"
        >
          Claude / MCP (Read-Only)
        </button>
      </div>

      <form id="api-token-form" phx-submit="save_token" class="space-y-4">
        <div>
          <label class="block text-xs font-medium text-neutral-700 dark:text-neutral-300 mb-1">
            Token Name / Application <span class="text-red-500">*</span>
          </label>
          <input
            type="text"
            name="token[name]"
            value={@form["name"]}
            required
            placeholder="e.g. Claude MCP (Read-Only), GitHub Actions CI, Prometheus Metrics"
            class="w-full px-3 py-2 text-xs border border-neutral-200 dark:border-neutral-700 rounded-md bg-transparent text-neutral-900 dark:text-neutral-100 focus:outline-none focus:border-blue-500"
          />
        </div>

        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-xs font-medium text-neutral-700 dark:text-neutral-300 mb-1">
              Access Role <span class="text-neutral-400">(Least Privilege)</span>
            </label>
            <select
              name="token[role]"
              class="w-full px-3 py-2 text-xs border border-neutral-200 dark:border-neutral-700 rounded-md bg-transparent text-neutral-900 dark:text-neutral-100 focus:outline-none focus:border-blue-500"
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
            <label class="block text-xs font-medium text-neutral-700 dark:text-neutral-300 mb-1">
              Expiration Period
            </label>
            <select
              name="token[expiry_preset]"
              class="w-full px-3 py-2 text-xs border border-neutral-200 dark:border-neutral-700 rounded-md bg-transparent text-neutral-900 dark:text-neutral-100 focus:outline-none focus:border-blue-500"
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
          <label class="block text-xs font-medium text-neutral-700 dark:text-neutral-300 mb-1">
            Allowed Source IPs / CIDR
            <span class="text-neutral-400 font-normal">(Optional, one per line)</span>
          </label>
          <textarea
            name="token[allowed_ips]"
            rows="2"
            placeholder="192.168.1.100&#10;10.0.0.0/8"
            class="w-full px-3 py-2 text-xs font-mono border border-neutral-200 dark:border-neutral-700 rounded-md bg-transparent text-neutral-900 dark:text-neutral-100 focus:outline-none focus:border-blue-500"
          >{@form["allowed_ips"]}</textarea>
          <p class="text-2xs text-neutral-500 mt-1">
            Leave empty to allow requests from any IP address.
          </p>
        </div>

        <div>
          <label class="block text-xs font-medium text-neutral-700 dark:text-neutral-300 mb-1">
            Allowed Request URL Patterns
            <span class="text-neutral-400 font-normal">(One per line)</span>
          </label>
          <textarea
            name="token[allowed_paths]"
            rows="3"
            class="w-full px-3 py-2 text-xs font-mono border border-neutral-200 dark:border-neutral-700 rounded-md bg-transparent text-neutral-900 dark:text-neutral-100 focus:outline-none focus:border-blue-500"
          >{@form["allowed_paths"] || "GET /api/v1/*"}</textarea>
          <p class="text-2xs text-neutral-500 mt-1">
            Supports methods and wildcards, e.g. <code class="text-blue-500">POST /mcp</code>, <code class="text-blue-500">GET /api/v1/applications*</code>.
          </p>
        </div>

        <div class="pt-4 border-t border-neutral-100 dark:border-neutral-800 flex items-center justify-end gap-3">
          <button
            type="button"
            phx-click="close_create_modal"
            class="px-4 py-2 text-xs text-neutral-600 hover:text-neutral-800 dark:text-neutral-400 transition-colors"
          >
            Cancel
          </button>
          <button
            id="submit-create-token"
            type="submit"
            class="px-4 py-2 text-xs font-medium bg-blue-600 hover:bg-blue-500 text-white rounded-md shadow-xs transition-colors"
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
      <div class="my-4 p-3.5 bg-neutral-50 dark:bg-neutral-800/80 rounded-md border border-neutral-200 dark:border-neutral-700">
        <label class="block text-3xs uppercase font-mono tracking-wider text-neutral-400 mb-1">
          Your API Secret Token
        </label>
        <div class="flex items-center justify-between gap-2">
          <code
            id="generated-token-value"
            class="text-xs font-mono break-all text-neutral-900 dark:text-neutral-100 selection:bg-blue-200"
          >
            {@generated_secret}
          </code>
        </div>
      </div>

      <div
        :if={@is_mcp? and @mcp_endpoint_url}
        id="mcp-claude-cli-snippet"
        class="my-4 p-3.5 bg-indigo-50/60 dark:bg-indigo-950/40 rounded-md border border-indigo-200 dark:border-indigo-800 space-y-3"
      >
        <div>
          <label class="block text-3xs uppercase font-mono tracking-wider text-indigo-600 dark:text-indigo-300 mb-1">
            Connect Claude Code (HTTP MCP)
          </label>
          <code class="block text-2xs font-mono break-all text-neutral-800 dark:text-neutral-200 select-all">
            claude mcp add --transport http ravner {@mcp_endpoint_url} --header "Authorization: Bearer {@generated_secret}"
          </code>
        </div>
        <div class="pt-2 border-t border-indigo-200/70 dark:border-indigo-800/70">
          <label class="block text-3xs uppercase font-mono tracking-wider text-indigo-600 dark:text-indigo-300 mb-1">
            Connect Claude Desktop (via mcp-remote)
          </label>
          <code class="block text-2xs font-mono break-all text-neutral-800 dark:text-neutral-200 select-all">
            npx -y mcp-remote {@mcp_endpoint_url} --header "Authorization: Bearer {@generated_secret}"
          </code>
        </div>
      </div>

      <div class="p-3 bg-amber-50 dark:bg-amber-900/20 border border-amber-200 dark:border-amber-800 rounded text-amber-800 dark:text-amber-300 text-xs">
        <.icon name="hero-exclamation-triangle" class="w-4 h-4 inline mr-1 text-amber-600" />
        For security reasons, Ravner only stores a one-way cryptographic SHA-256 hash. You must store this token in your password manager or CI secrets immediately.
      </div>
      <:footer>
        <button
          id="btn-confirm-token-copied"
          type="button"
          phx-click="close_secret_modal"
          class="px-4 py-2 text-xs font-medium bg-neutral-900 hover:bg-neutral-800 text-white dark:bg-white dark:text-neutral-900 dark:hover:bg-neutral-100 rounded-md transition-colors"
        >
          Done, I have copied it
        </button>
      </:footer>
    </.synergy_modal>
    """
  end
end
