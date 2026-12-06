defmodule Ravner.DeliverySettings do
  @moduledoc """
  DB-backed configuration for email and SMS delivery providers.
  Settings are stored encrypted and take precedence over env vars.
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

  @spec email_providers() :: map()
  def email_providers, do: @email_providers

  @spec sms_providers() :: map()
  def sms_providers, do: @sms_providers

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

  @spec email_from_address() :: String.t()
  def email_from_address, do: get("email_from_address") || "noreply@example.com"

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

  defp gcm_key do
    secret_base = Application.fetch_env!(:ravner, :endpoint).config(:secret_key_base)
    :crypto.hash(:sha256, @gcm_aad <> ":" <> secret_base)
  end

  defp legacy_secret_key do
    Application.fetch_env!(:ravner, :endpoint).config(:secret_key_base)
    |> binary_part(0, 32)
  end
end
