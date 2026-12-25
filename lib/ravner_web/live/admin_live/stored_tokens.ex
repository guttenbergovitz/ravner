defmodule RavnerWeb.AdminLive.StoredTokens do
  @moduledoc """
  Lists the VCS tokens kept in the database, with how each is stored and what to do
  about it. Rows carry no token material.
  """
  use RavnerWeb, :html

  alias Ravner.Crypto.TokenStore
  alias Ravner.Integrations.VCS

  @doc "One row per stored integration, safe to keep in socket assigns."
  def rows do
    Enum.map(VCS.list_integrations(), fn i ->
      %{
        id: i.id,
        name: i.name,
        provider: i.provider,
        workspace: i.workspace,
        state: TokenStore.token_state(i),
        create_url: create_url(i)
      }
    end)
  end

  attr :rows, :list, required: true
  attr :encryption, :atom, required: true, doc: "`Ravner.Crypto.TokenStore.status/0`"

  def stored_tokens(assigns) do
    ~H"""
    <div :if={@rows != []} id="stored-tokens" class="card-line p-4 mt-4">
      <h3 class="font-normal mb-1">Stored tokens</h3>
      <p :if={hint(@encryption)} class="text-xs text-(--warning) mb-3">{hint(@encryption)}</p>

      <div
        :for={row <- @rows}
        id={"stored-token-#{row.id}"}
        class="py-3 border-t border-(--border) text-xs"
      >
        <div class="flex items-center justify-between gap-3">
          <span>
            <strong class="text-(--text-strong)">{row.name}</strong>
            <span class="text-(--muted)">· {row.provider} · {row.workspace}</span>
          </span>
          <span class={["flex items-center gap-1", state_class(row.state)]}>
            <.icon name={state_icon(row.state)} class="w-3.5 h-3.5" /> {state_label(row.state)}
          </span>
        </div>

        <div :if={row.state != :encrypted} class="flex flex-wrap items-center gap-3 mt-2">
          <button
            :if={row.state == :plaintext and @encryption == :plaintext_stored}
            id={"encrypt-token-#{row.id}"}
            type="button"
            phx-click="encrypt_token"
            phx-value-id={row.id}
            data-confirm="Encrypt this token and delete the plain text copy? Without the encryption key it cannot be recovered."
            class="btn-line text-xs"
          >
            Encrypt
          </button>

          <form id={"replace-token-#{row.id}"} phx-submit="replace_token" class="flex gap-2">
            <input type="hidden" name="integration_id" value={row.id} />
            <input
              type="password"
              name="token"
              required
              autocomplete="off"
              placeholder="Paste a new token"
              aria-label={"New token for #{row.name}"}
              class="input-line text-(--text-strong) placeholder:text-(--muted)"
            />
            <button type="submit" class="btn-line text-xs">Replace</button>
          </form>

          <a href={row.create_url} target="_blank" rel="noopener noreferrer" class="underline">
            Create a new token
          </a>
        </div>
      </div>
    </div>
    """
  end

  defp hint(:not_configured),
    do:
      "Setting RAVNER_ENCRYPTION_KEY is recommended (openssl rand -base64 32). " <>
        "Until then tokens are kept in plain text."

  defp hint(:plaintext_stored),
    do:
      "An encryption key is set. Encrypt the remaining tokens, or replace them with new ones. " <>
        "Older database backups still contain the plain text, so replacing is safest."

  defp hint(:invalid_key),
    do: "RAVNER_ENCRYPTION_KEY is not 32 base64-encoded bytes, so nothing can be encrypted."

  defp hint(:key_mismatch),
    do: "RAVNER_ENCRYPTION_KEY does not match the key used before. Restore the previous value."

  defp hint(:unreadable),
    do:
      "Tokens are encrypted but RAVNER_ENCRYPTION_KEY is not set. Restore it or paste new tokens."

  defp hint(_), do: nil

  defp state_label(:plaintext), do: "Stored in plain text"
  defp state_label(:encrypted), do: "Encrypted"
  defp state_label(:unreadable), do: "Cannot be decrypted"
  defp state_label(:none), do: "No token"

  defp state_class(:encrypted), do: "text-(--success)"
  defp state_class(:unreadable), do: "text-(--danger)"
  defp state_class(_), do: "text-(--warning)"

  defp state_icon(:encrypted), do: "hero-lock-closed"
  defp state_icon(_), do: "hero-exclamation-triangle"

  defp create_url(%{provider: "github"}), do: "https://github.com/settings/tokens"

  defp create_url(%{provider: "gitlab", settings: settings}) do
    host =
      case settings["base_url"] do
        "https://" <> _ = url -> String.replace(url, ~r{(/api/v4)?/*$}, "")
        _ -> "https://gitlab.com"
      end

    host <> "/-/user_settings/personal_access_tokens"
  end

  defp create_url(%{token_type: "repository", workspace: ws, repo_slug: repo}),
    do: "https://bitbucket.org/#{URI.encode(ws)}/#{URI.encode(repo || "")}/admin/access-tokens"

  defp create_url(%{workspace: ws}),
    do: "https://bitbucket.org/#{URI.encode(ws)}/workspace/settings/access-tokens"
end
