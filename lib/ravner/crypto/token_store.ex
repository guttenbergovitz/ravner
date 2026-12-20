defmodule Ravner.Crypto.TokenStore do
  @moduledoc """
  Reads and writes VCS tokens with the encrypted copy when a data key is available.

  The application never requires the key. Reads:
    * encrypted copy present and key available: decrypt it;
    * decryption fails, or no key: use the plaintext copy, as before, and log it.

  Writes: with a key, the token is also stored encrypted (`token_enc`); the plaintext
  stays until the plaintext column is removed in a later release. Without a key, writes
  are unchanged.

  `status/0` tells the admin page whether the key is in place and whether every token
  has an encrypted copy.
  """

  import Ecto.Query

  require Logger

  alias Ravner.Crypto.Keyring
  alias Ravner.Integrations.VcsIntegration
  alias Ravner.Repo

  @typedoc "Status shown on the system page."
  @type status :: :no_tokens | :not_configured | :backfill_pending | :encrypted

  @spec read(VcsIntegration.t() | nil) :: String.t() | nil
  def read(nil), do: nil

  def read(%VcsIntegration{token_enc: enc} = integration) when is_binary(enc) do
    case Keyring.decrypt(enc) do
      {:ok, token} ->
        token

      {:error, reason} ->
        Logger.warning(
          "VCS token #{integration.id} not decrypted (#{inspect(reason)}); using plaintext copy"
        )

        integration.token
    end
  end

  def read(%VcsIntegration{token: token}), do: token

  @doc "Adds the encrypted copy to a changeset when a key is available. Otherwise no change."
  @spec put_encrypted(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def put_encrypted(changeset) do
    case Ecto.Changeset.get_change(changeset, :token) do
      token when is_binary(token) and token != "" ->
        case Keyring.encrypt(token) do
          {:ok, enc} ->
            Ecto.Changeset.put_change(changeset, :token_enc, enc)

          {:error, reason} ->
            if reason != :no_key,
              do: Logger.warning("VCS token saved without encrypted copy: #{inspect(reason)}")

            changeset
        end

      _ ->
        changeset
    end
  end

  @spec status() :: status()
  def status do
    any_token? =
      Repo.exists?(
        from(i in VcsIntegration, where: not is_nil(i.token) or not is_nil(i.token_enc))
      )

    pending =
      Repo.aggregate(
        from(i in VcsIntegration, where: not is_nil(i.token) and is_nil(i.token_enc)),
        :count
      )

    cond do
      not any_token? -> :no_tokens
      match?({:error, _}, Keyring.active_dek()) -> :not_configured
      pending > 0 -> :backfill_pending
      true -> :encrypted
    end
  end
end
