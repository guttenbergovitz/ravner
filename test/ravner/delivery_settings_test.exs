defmodule Ravner.DeliverySettingsTest do
  use Ravner.DataCase, async: true

  alias Ravner.DeliverySettings
  alias Ravner.DeliverySettings.Setting
  alias Ravner.Repo

  describe "plain and encrypted settings" do
    test "stores and retrieves plaintext settings" do
      assert {:ok, _} = DeliverySettings.set("email_provider", "postmark")
      assert DeliverySettings.get("email_provider") == "postmark"
      assert DeliverySettings.current_email_provider() == "postmark"
      assert DeliverySettings.get_all()["email_provider"] == "postmark"
    end

    test "encrypts secret settings with versioned AES-256-GCM envelope and random nonces" do
      assert {:ok, first} =
               DeliverySettings.set("email_smtp_password", "s3cr3t-pass", secret: true)

      assert is_nil(first.value_plain)
      assert <<"RVN1", _iv::binary-12, _tag::binary-16, _ct::binary>> = first.value_encrypted
      assert DeliverySettings.get("email_smtp_password") == "s3cr3t-pass"
      assert DeliverySettings.get_all()["email_smtp_password"] == "s3cr3t-pass"

      # Re-saving the same value must produce a fresh random nonce/ciphertext
      assert {:ok, second} =
               DeliverySettings.set("email_smtp_password", "s3cr3t-pass", secret: true)

      refute second.value_encrypted == first.value_encrypted
      assert DeliverySettings.get("email_smtp_password") == "s3cr3t-pass"
    end

    test "rejects tampered AES-256-GCM ciphertexts" do
      assert {:ok, setting} =
               DeliverySettings.set("email_sendgrid_api_key", "SG.real-key", secret: true)

      <<prefix::binary-32, first_byte, rest::binary>> = setting.value_encrypted
      tampered = <<prefix::binary-32, Bitwise.bxor(first_byte, 0xFF), rest::binary>>

      setting
      |> Setting.changeset(%{value_encrypted: tampered})
      |> Repo.update!()

      assert DeliverySettings.get("email_sendgrid_api_key") == nil
    end

    test "rejects truncated RVN1 envelopes" do
      Repo.insert!(%Setting{
        key: "truncated_secret",
        value_encrypted: "RVN1short"
      })

      assert DeliverySettings.get("truncated_secret") == nil
    end

    test "decrypts legacy AES-256-CTR records and upgrades to AES-256-GCM on re-save" do
      legacy_key = RavnerWeb.Endpoint.config(:secret_key_base) |> binary_part(0, 32)

      legacy_ciphertext =
        :crypto.crypto_one_time(:aes_256_ctr, legacy_key, <<0::128>>, "legacy-token-123", true)

      Repo.insert!(%Setting{
        key: "legacy_twilio_auth_token",
        value_encrypted: legacy_ciphertext
      })

      assert DeliverySettings.get("legacy_twilio_auth_token") == "legacy-token-123"

      assert {:ok, upgraded} =
               DeliverySettings.set("legacy_twilio_auth_token", "legacy-token-123", secret: true)

      assert <<"RVN1", _::binary>> = upgraded.value_encrypted
      assert DeliverySettings.get("legacy_twilio_auth_token") == "legacy-token-123"
    end

    test "deletes existing settings cleanly" do
      assert {:ok, _} = DeliverySettings.set("sms_provider", "twilio")
      assert {:ok, _} = DeliverySettings.delete("sms_provider")
      assert DeliverySettings.get("sms_provider") == nil
      assert DeliverySettings.delete("nonexistent_key") == :ok
    end

    test "get_plain_settings omits encrypted secret values" do
      assert {:ok, _} = DeliverySettings.set("email_from_name", "Ravner Ops")
      assert {:ok, _} = DeliverySettings.set("email_smtp_password", "top-secret-pw", secret: true)

      plain = DeliverySettings.get_plain_settings()
      assert plain["email_from_name"] == "Ravner Ops"
      refute Map.has_key?(plain, "email_smtp_password")
      assert DeliverySettings.configured?("email_smtp_password")
      refute DeliverySettings.configured?("missing_key")
    end
  end

  describe "ChatOps channel settings" do
    test "encrypts webhook URLs, preserves secrets on blank re-save, and never exposes plaintext in status" do
      slack_url = "https://hooks.slack.com/services/T111/B222/SECRETTOKEN"

      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("slack", %{
                 "enabled" => "true",
                 "secret" => slack_url
               })

      assert DeliverySettings.get("chatops_slack_webhook_url") == slack_url
      assert DeliverySettings.chatops_channel_enabled?(:slack)

      status = DeliverySettings.chatops_status()["slack"]
      assert status.enabled? == true
      assert status.secret_configured? == true
      assert status.ready? == true
      refute inspect(status) =~ "SECRETTOKEN"

      # Re-saving with blank secret disables channel but preserves the encrypted URL
      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("slack", %{
                 "enabled" => "false",
                 "secret" => ""
               })

      assert DeliverySettings.get("chatops_slack_webhook_url") == slack_url
      refute DeliverySettings.chatops_channel_enabled?(:slack)

      # Clearing removes the secret and marks channel unconfigured
      assert {:ok, :cleared} = DeliverySettings.clear_chatops_channel("slack")
      assert DeliverySettings.get("chatops_slack_webhook_url") == nil
      refute DeliverySettings.chatops_status()["slack"].secret_configured?
    end

    test "requires both bot token and chat_id for Telegram readiness" do
      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("telegram", %{
                 "enabled" => "true",
                 "secret" => "123456:AAH-bot-token",
                 "chat_id" => ""
               })

      status = DeliverySettings.chatops_status()["telegram"]
      assert status.secret_configured? == true
      assert status.ready? == false
      refute DeliverySettings.chatops_channel_enabled?("telegram")

      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("telegram", %{
                 "enabled" => "true",
                 "secret" => "",
                 "chat_id" => "-10099887766"
               })

      status = DeliverySettings.chatops_status()["telegram"]
      assert status.ready? == true
      assert status.extra["chat_id"] == "-10099887766"
      assert DeliverySettings.chatops_channel_enabled?(:telegram)
    end

    test "returns error for unknown ChatOps channels" do
      assert {:error, :unknown_channel} =
               DeliverySettings.save_chatops_channel("irc", %{"secret" => "x"})

      assert {:error, :unknown_channel} = DeliverySettings.clear_chatops_channel("irc")
    end
  end
end
