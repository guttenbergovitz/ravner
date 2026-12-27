defmodule Ravner.DeliverySettings do
  @moduledoc """
  DB-backed configuration for email, SMS, and ChatOps (Slack, Microsoft Teams,
  Discord, Telegram) delivery providers.
  Secret credentials are stored encrypted with AES-256-GCM and take precedence
  over environment variables.
  """

  use Boundary, top_level?: true, deps: [Ravner.Repo]

  alias Ravner.Repo

  defmodule Setting do
    use Ecto.Schema
    import Ecto.Changeset

    @type t :: %__MODULE__{}

    schema "delivery_settings" do
      field :key, :string
      field :value_encrypted, :binary
      field :value_plain, :string

      timestamps(type: :utc_datetime)
    end

    def changeset(setting, attrs) do
      setting
      |> cast(attrs, [:key, :value_encrypted, :value_plain])
      |> validate_required([:key])
      |> unique_constraint(:key)
    end
  end

  @gcm_magic "RVN1"
  @gcm_aad "ravner:delivery_settings:v1"

  # --- Email providers ---
  @email_providers %{
    "smtp" => %{
      label: "SMTP",
      fields: ["smtp_host", "smtp_port", "smtp_username", "smtp_password", "smtp_ssl"]
    },
    "aws_ses" => %{
      label: "Amazon SES",
      fields: ["ses_region", "ses_access_key", "ses_secret_key"]
    },
    "sendgrid" => %{label: "SendGrid", fields: ["sendgrid_api_key"]},
    "mailgun" => %{label: "Mailgun", fields: ["mailgun_api_key", "mailgun_domain"]},
    "postmark" => %{label: "Postmark", fields: ["postmark_api_key"]}
  }

  # --- SMS providers ---
  @sms_providers %{
    "aws_sns" => %{
      label: "Amazon SNS",
      fields: ["sns_region", "sns_access_key", "sns_secret_key", "sns_sender_id"]
    },
    "twilio" => %{
      label: "Twilio",
      fields: ["twilio_account_sid", "twilio_auth_token", "twilio_from_number"]
    },
    "log" => %{label: "Log (dev/test)", fields: []}
  }

  # --- ChatOps channels ---
  @chatops_channels [
    %{
      id: "slack",
      label: "Slack",
      description: "Incoming Webhook URL for Slack Block Kit alerts",
      secret_key: "chatops_slack_webhook_url",
      secret_label: "Incoming Webhook URL",
      secret_placeholder: "https://hooks.slack.com/services/T00000/B00000/XXXX",
      enabled_key: "chatops_slack_enabled",
      extra_fields: []
    },
    %{
      id: "teams",
      label: "Microsoft Teams",
      description: "Incoming Webhook or Workflows URL for Adaptive Cards",
      secret_key: "chatops_teams_webhook_url",
      secret_label: "Webhook URL",
      secret_placeholder: "https://example.webhook.office.com/webhookb2/...",
      enabled_key: "chatops_teams_enabled",
      extra_fields: []
    },
    %{
      id: "discord",
      label: "Discord",
      description: "Channel Webhook URL for rich Discord embeds",
      secret_key: "chatops_discord_webhook_url",
      secret_label: "Webhook URL",
      secret_placeholder: "https://discord.com/api/webhooks/...",
      enabled_key: "chatops_discord_enabled",
      extra_fields: []
    },
    %{
      id: "telegram",
      label: "Telegram",
      description: "Telegram Bot API token and target Chat / Group ID",
      secret_key: "chatops_telegram_bot_token",
      secret_label: "Bot Token",
      secret_placeholder: "123456789:AAH...",
      enabled_key: "chatops_telegram_enabled",
      extra_fields: [
        %{
          key: "chatops_telegram_chat_id",
          name: "chat_id",
          label: "Chat ID / Group ID",
          placeholder: "-1001234567890"
        }
      ]
    }
  ]

  @chatops_channels_by_id Map.new(@chatops_channels, &{&1.id, &1})

  @spec email_providers() :: map()
  def email_providers, do: @email_providers

  @spec sms_providers() :: map()
  def sms_providers, do: @sms_providers

  @spec chatops_channels() :: [map()]
  def chatops_channels, do: @chatops_channels

  # --- CRUD ---

  @spec get(String.t()) :: String.t() | nil
  def get(key) do
    case Repo.get_by(Setting, key: key) do
      nil -> nil
      %{value_plain: val} when is_binary(val) and val != "" -> val
      %{value_encrypted: enc} when is_binary(enc) -> decrypt(enc)
      _ -> nil
    end
  end

  @spec get_all() :: %{optional(String.t()) => String.t() | nil}
  def get_all do
    Setting
    |> Repo.all()
    |> Map.new(fn s ->
      val =
        if s.value_plain && s.value_plain != "",
          do: s.value_plain,
          else: decrypt(s.value_encrypted)

      {s.key, val}
    end)
  end

  @doc """
  Returns only non-secret (plaintext) settings for safe rendering in admin UI assigns.
  Encrypted secrets are never included in the returned map.
  """
  @spec get_plain_settings() :: %{optional(String.t()) => String.t()}
  def get_plain_settings do
    Setting
    |> Repo.all()
    |> Enum.reduce(%{}, fn
      %{key: key, value_plain: val}, acc when is_binary(val) and val != "" ->
        Map.put(acc, key, val)

      _, acc ->
        acc
    end)
  end

  @doc """
  Returns true when a setting exists and has a non-empty (plain or decryptable secret) value.
  """
  @spec configured?(String.t()) :: boolean()
  def configured?(key) when is_binary(key) do
    case get(key) do
      val when is_binary(val) and val != "" -> true
      _ -> false
    end
  end

  @doc """
  Returns a UI-safe status summary for all ChatOps channels without exposing any secret values.
  """
  @spec chatops_status() :: %{optional(String.t()) => map()}
  def chatops_status do
    all_records = Repo.all(Setting) |> Map.new(&{&1.key, &1})

    Map.new(@chatops_channels, fn channel ->
      secret_configured? = record_configured?(Map.get(all_records, channel.secret_key))
      enabled? = record_plain(Map.get(all_records, channel.enabled_key)) == "true"

      extra =
        Map.new(channel.extra_fields, fn field ->
          {field.name, record_plain(Map.get(all_records, field.key)) || ""}
        end)

      extras_present? =
        Enum.all?(channel.extra_fields, fn field ->
          Map.get(extra, field.name, "") != ""
        end)

      {channel.id,
       %{
         enabled?: enabled?,
         secret_configured?: secret_configured?,
         ready?: secret_configured? and extras_present?,
         extra: extra
       }}
    end)
  end

  @doc """
  Returns true when the given ChatOps channel is both enabled and has valid credentials configured.
  """
  @spec chatops_channel_enabled?(String.t() | atom()) :: boolean()
  def chatops_channel_enabled?(channel_id) do
    id = to_string(channel_id)

    case Map.get(chatops_status(), id) do
      %{enabled?: true, ready?: true} -> true
      _ -> false
    end
  end

  @doc """
  Saves configuration for a ChatOps channel. Secret values are encrypted with AES-256-GCM
  and only overwritten when a non-empty value is submitted.
  """
  @spec save_chatops_channel(String.t(), map()) :: {:ok, :saved} | {:error, :unknown_channel}
  def save_chatops_channel(channel_id, params) when is_binary(channel_id) and is_map(params) do
    case Map.fetch(@chatops_channels_by_id, channel_id) do
      {:ok, channel} ->
        enabled_val = if params["enabled"] in ["true", "on", true], do: "true", else: "false"
        set(channel.enabled_key, enabled_val)

        secret_val = params["secret"] |> to_string() |> String.trim()
        if secret_val != "", do: set(channel.secret_key, secret_val, secret: true)

        Enum.each(channel.extra_fields, fn field ->
          extra_val = params[field.name] |> to_string() |> String.trim()
          set(field.key, extra_val)
        end)

        {:ok, :saved}

      :error ->
        {:error, :unknown_channel}
    end
  end

  @doc """
  Clears stored credentials and disables the specified ChatOps channel.
  """
  @spec clear_chatops_channel(String.t()) :: {:ok, :cleared} | {:error, :unknown_channel}
  def clear_chatops_channel(channel_id) when is_binary(channel_id) do
    case Map.fetch(@chatops_channels_by_id, channel_id) do
      {:ok, channel} ->
        delete(channel.secret_key)
        set(channel.enabled_key, "false")
        Enum.each(channel.extra_fields, fn field -> delete(field.key) end)
        {:ok, :cleared}

      :error ->
        {:error, :unknown_channel}
    end
  end

  @spec set(String.t(), String.t() | nil, keyword()) ::
          {:ok, Setting.t()} | {:error, Ecto.Changeset.t()}
  def set(key, value, opts \\ []) do
    secret? = Keyword.get(opts, :secret, false)

    attrs =
      if secret? do
        %{key: key, value_encrypted: encrypt(value), value_plain: nil}
      else
        %{key: key, value_plain: value, value_encrypted: nil}
      end

    case Repo.get_by(Setting, key: key) do
      nil ->
        %Setting{}
        |> Setting.changeset(attrs)
        |> Repo.insert()

      existing ->
        existing
        |> Setting.changeset(attrs)
        |> Repo.update()
    end
  end

  @spec delete(String.t()) :: :ok | {:ok, Setting.t()} | {:error, Ecto.Changeset.t()}
  def delete(key) do
    case Repo.get_by(Setting, key: key) do
      nil -> :ok
      setting -> Repo.delete(setting)
    end
  end

  # --- Enterprise OIDC SSO & Issue Trackers (ADR 0022) ---

  @doc """
  Returns a UI-safe status summary for Enterprise OIDC SSO without exposing the Client Secret.
  """
  @spec oidc_status() :: map()
  def oidc_status do
    enabled? = get("oidc_enabled") == "true"
    provider_label = get("oidc_provider_label") || "Corporate SSO"
    issuer_url = get("oidc_issuer_url") || ""
    client_id = get("oidc_client_id") || ""
    secret_configured? = configured?("oidc_client_secret")
    allowed_domains = get("oidc_allowed_domains") || ""
    auto_provision? = get("oidc_auto_provision") == "true"
    default_role = get("oidc_default_role") || "viewer"

    ready? =
      enabled? and String.trim(issuer_url) != "" and String.trim(client_id) != "" and
        secret_configured?

    %{
      enabled?: enabled?,
      ready?: ready?,
      provider_label: provider_label,
      issuer_url: issuer_url,
      client_id: client_id,
      secret_configured?: secret_configured?,
      allowed_domains: allowed_domains,
      auto_provision?: auto_provision?,
      default_role: default_role
    }
  end

  @spec save_oidc_settings(map()) :: {:ok, :saved}
  def save_oidc_settings(params) when is_map(params) do
    enabled = if params["enabled"] in [true, "true", "on", "1"], do: "true", else: "false"

    auto_prov =
      if params["auto_provision"] in [true, "true", "on", "1"], do: "true", else: "false"

    set("oidc_enabled", enabled)
    set("oidc_provider_label", String.trim(params["provider_label"] || "Corporate SSO"))
    set("oidc_issuer_url", String.trim(params["issuer_url"] || ""))
    set("oidc_client_id", String.trim(params["client_id"] || ""))
    set("oidc_allowed_domains", String.trim(params["allowed_domains"] || ""))
    set("oidc_auto_provision", auto_prov)
    set("oidc_default_role", String.trim(params["default_role"] || "viewer"))

    secret = String.trim(params["client_secret"] || "")
    if secret != "", do: set("oidc_client_secret", secret, secret: true)

    {:ok, :saved}
  end

  @spec clear_oidc_secret() :: {:ok, :cleared}
  def clear_oidc_secret do
    delete("oidc_client_secret")
    set("oidc_enabled", "false")
    {:ok, :cleared}
  end

  @doc """
  Returns a UI-safe status summary for Jira and GitHub Issues integrations.
  """
  @spec issue_tracker_status() :: map()
  def issue_tracker_status do
    jira_enabled? = get("jira_enabled") == "true"
    jira_url = get("jira_base_url") || ""
    jira_email = get("jira_email") || ""
    jira_project = get("jira_project_key") || ""
    jira_type = get("jira_issue_type") || "Task"
    jira_token? = configured?("jira_api_token")

    gh_enabled? = get("github_issues_enabled") == "true"
    gh_repo = get("github_issues_default_repo") || ""
    gh_token? = configured?("github_issues_token")

    %{
      jira: %{
        enabled?: jira_enabled?,
        ready?:
          jira_enabled? and jira_url != "" and jira_email != "" and jira_project != "" and
            jira_token?,
        base_url: jira_url,
        email: jira_email,
        project_key: jira_project,
        issue_type: jira_type,
        token_configured?: jira_token?
      },
      github: %{
        enabled?: gh_enabled?,
        ready?: gh_enabled? and gh_repo != "" and gh_token?,
        default_repo: gh_repo,
        token_configured?: gh_token?
      }
    }
  end

  @spec save_jira_settings(map()) :: {:ok, :saved}
  def save_jira_settings(params) when is_map(params) do
    enabled = if params["enabled"] in [true, "true", "on", "1"], do: "true", else: "false"
    set("jira_enabled", enabled)
    set("jira_base_url", String.trim(params["base_url"] || "") |> String.trim_trailing("/"))
    set("jira_email", String.trim(params["email"] || ""))
    set("jira_project_key", String.trim(params["project_key"] || ""))
    set("jira_issue_type", String.trim(params["issue_type"] || "Task"))

    token = String.trim(params["api_token"] || "")
    if token != "", do: set("jira_api_token", token, secret: true)
    {:ok, :saved}
  end

  @spec clear_jira_settings() :: {:ok, :cleared}
  def clear_jira_settings do
    delete("jira_api_token")
    set("jira_enabled", "false")
    {:ok, :cleared}
  end

  @spec save_github_issues_settings(map()) :: {:ok, :saved}
  def save_github_issues_settings(params) when is_map(params) do
    enabled = if params["enabled"] in [true, "true", "on", "1"], do: "true", else: "false"
    set("github_issues_enabled", enabled)
    set("github_issues_default_repo", String.trim(params["default_repo"] || ""))

    token = String.trim(params["token"] || "")
    if token != "", do: set("github_issues_token", token, secret: true)
    {:ok, :saved}
  end

  @spec clear_github_issues_settings() :: {:ok, :cleared}
  def clear_github_issues_settings do
    delete("github_issues_token")
    set("github_issues_enabled", "false")
    {:ok, :cleared}
  end

  # --- Provider helpers ---

  @spec current_email_provider() :: String.t()
  def current_email_provider do
    get("email_provider") || "smtp"
  end

  @spec current_sms_provider() :: String.t()
  def current_sms_provider do
    get("sms_provider") || "log"
  end

  @spec email_from_name() :: String.t()
  def email_from_name, do: get("email_from_name") || "Ravner"

  @doc "The saved sender address, or the one set on the server."
  @spec email_from_address() :: String.t()
  def email_from_address do
    get("email_from_address") || Application.get_env(:ravner, :mail_from, "noreply@example.com")
  end

  @doc """
  Saved credentials of an SMS provider by field name, or nil when some are missing. They are
  used as one set, so a saved account is never paired with a password from the server.
  """
  @spec sms_credentials(String.t()) :: %{String.t() => String.t()} | nil
  def sms_credentials(provider) do
    fields = get_in(@sms_providers, [provider, :fields]) || []
    values = Map.new(fields, &{&1, get("sms_#{&1}")})
    required = fields -- ["sns_sender_id"]
    if required != [] and Enum.all?(required, &values[&1]), do: values
  end

  # --- Encryption (AES-256-GCM with domain-separated key derived from secret_key_base) ---

  defp encrypt(nil), do: nil
  defp encrypt(""), do: nil

  defp encrypt(value) when is_binary(value) do
    iv = :crypto.strong_rand_bytes(12)

    {ciphertext, tag} =
      :crypto.crypto_one_time_aead(:aes_256_gcm, gcm_key(), iv, value, @gcm_aad, true)

    @gcm_magic <> iv <> tag <> ciphertext
  end

  defp decrypt(nil), do: nil

  defp decrypt(<<@gcm_magic, iv::binary-12, tag::binary-16, ciphertext::binary>>) do
    case :crypto.crypto_one_time_aead(
           :aes_256_gcm,
           gcm_key(),
           iv,
           ciphertext,
           @gcm_aad,
           tag,
           false
         ) do
      plaintext when is_binary(plaintext) -> plaintext
      :error -> nil
    end
  rescue
    _e in [ErlangError, ArgumentError] -> nil
  end

  # Reject truncated RVN1 envelopes instead of falling through to legacy CTR decryption
  defp decrypt(<<@gcm_magic, _rest::binary>>), do: nil

  # Backward-compatible read path for legacy AES-256-CTR ciphertexts created prior to AES-256-GCM upgrade.
  # Never used for encryption; records are automatically upgraded to AES-256-GCM on next write.
  defp decrypt(legacy_ciphertext) when is_binary(legacy_ciphertext) do
    :crypto.crypto_one_time(
      :aes_256_ctr,
      legacy_secret_key(),
      <<0::128>>,
      legacy_ciphertext,
      false
    )
  rescue
    _e in [ErlangError, ArgumentError] -> nil
  end

  defp record_plain(%{value_plain: val}) when is_binary(val) and val != "", do: val
  defp record_plain(_), do: nil

  defp record_configured?(%{value_plain: val}) when is_binary(val) and val != "", do: true

  defp record_configured?(%{value_encrypted: enc}) when is_binary(enc) do
    case decrypt(enc) do
      val when is_binary(val) and val != "" -> true
      _ -> false
    end
  end

  defp record_configured?(_), do: false

  defp gcm_key do
    secret_base = Application.fetch_env!(:ravner, :endpoint).config(:secret_key_base)
    :crypto.hash(:sha256, @gcm_aad <> ":" <> secret_base)
  end

  defp legacy_secret_key do
    Application.fetch_env!(:ravner, :endpoint).config(:secret_key_base)
    |> binary_part(0, 32)
  end
end
