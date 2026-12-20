defmodule Ravner.Crypto.KeyProvider.Env do
  @moduledoc """
  Wraps data keys under a master key from the `RAVNER_ENCRYPTION_KEY` environment variable.

  The variable holds 32 random bytes, base64 encoded (`openssl rand -base64 32`). Wrapping
  is AES-256-GCM with a fresh random nonce, so the same DEK wraps to a different value each
  time. Works on any host: no cloud service is involved.
  """

  @behaviour Ravner.Crypto.KeyProvider

  @env "RAVNER_ENCRYPTION_KEY"
  @iv_bytes 12
  @tag_bytes 16
  @aad "ravner:dek:v1"

  @impl true
  def id, do: "env"

  @impl true
  def wrap(dek) when is_binary(dek) and byte_size(dek) == 32 do
    with {:ok, master} <- master_key() do
      iv = :crypto.strong_rand_bytes(@iv_bytes)
      {ciphertext, tag} = :crypto.crypto_one_time_aead(:aes_256_gcm, master, iv, dek, @aad, true)

      {:ok, iv <> tag <> ciphertext}
    end
  end

  def wrap(_), do: {:error, :invalid_dek}

  @impl true
  def unwrap(<<iv::binary-size(@iv_bytes), tag::binary-size(@tag_bytes), ciphertext::binary>>) do
    with {:ok, master} <- master_key() do
      case :crypto.crypto_one_time_aead(:aes_256_gcm, master, iv, ciphertext, @aad, tag, false) do
        dek when is_binary(dek) -> {:ok, dek}
        :error -> {:error, :unwrap_failed}
      end
    end
  end

  def unwrap(_), do: {:error, :malformed}

  @doc "Decodes the master key from the environment. Returns an error, never a default."
  @spec master_key() :: {:ok, binary()} | {:error, :missing_key | :invalid_key}
  def master_key do
    case System.get_env(@env) do
      nil -> {:error, :missing_key}
      "" -> {:error, :missing_key}
      encoded -> decode(encoded)
    end
  end

  defp decode(encoded) do
    case Base.decode64(String.trim(encoded)) do
      {:ok, key} when byte_size(key) == 32 -> {:ok, key}
      _ -> {:error, :invalid_key}
    end
  end
end
