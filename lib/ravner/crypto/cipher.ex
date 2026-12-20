defmodule Ravner.Crypto.Cipher do
  @moduledoc """
  AES-256-GCM field encryption under a 32-byte data key.

  Output layout: version byte, 12-byte nonce, 16-byte tag, ciphertext. The version byte
  lets a future format coexist with this one.
  """

  @version 1
  @iv_bytes 12
  @tag_bytes 16

  @spec encrypt(binary(), binary()) :: binary()
  def encrypt(plaintext, dek) when is_binary(plaintext) and byte_size(dek) == 32 do
    iv = :crypto.strong_rand_bytes(@iv_bytes)

    {ciphertext, tag} =
      :crypto.crypto_one_time_aead(:aes_256_gcm, dek, iv, plaintext, <<@version>>, true)

    <<@version, iv::binary, tag::binary, ciphertext::binary>>
  end

  @spec decrypt(binary(), binary()) :: {:ok, binary()} | {:error, :malformed | :decrypt_failed}
  def decrypt(
        <<@version, iv::binary-size(@iv_bytes), tag::binary-size(@tag_bytes), ct::binary>>,
        dek
      )
      when byte_size(dek) == 32 do
    case :crypto.crypto_one_time_aead(:aes_256_gcm, dek, iv, ct, <<@version>>, tag, false) do
      plain when is_binary(plain) -> {:ok, plain}
      :error -> {:error, :decrypt_failed}
    end
  end

  def decrypt(_, _), do: {:error, :malformed}
end
