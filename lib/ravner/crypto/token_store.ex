defmodule Ravner.Crypto.TokenStore do
  @moduledoc """
  Reads and writes VCS tokens, encrypted when a key is available.

  The application never requires the key. Writes: with a key only the encrypted value
  (`token_enc`) is stored; without one the token stays in plaintext. Reads use the
  encrypted value and fall back to a plaintext copy where one still exists.

  Tokens stored before the key was set keep their plaintext until an admin encrypts
  them (`encrypt_stored/1`). Losing the key makes encrypted tokens unreadable: they
  have to be issued again at the provider.
  """

  import Ecto.Query

  require Logger

  alias Ravner.Crypto.Keyring
  alias Ravner.Integrations.VcsIntegration
  alias Ravner.Repo

  @typedoc "State of one stored token."
  @type token_state :: :plaintext | :encrypted | :unreadable | :none

  @typedoc "Status shown on the system page."
  @type status ::
          :no_tokens
          | :not_configured
          | :invalid_key
          | :key_mismatch
          | :plaintext_stored
          | :unreadable
          | :encrypted

  @spec read(VcsIntegration.t() | nil) :: String.t() | nil
  def read(nil), do: nil

  def read(%VcsIntegration{token_enc: enc} = integration) when is_binary(enc) do
    case Keyring.decrypt(enc) do
      {:ok, token} ->
        token

      {:error, reason} ->
        Logger.warning("VCS token #{integration.id} not decrypted: #{inspect(reason)}")
        integration.token
    end
  end

  def read(%VcsIntegration{token: token}), do: token

  @spec token_state(VcsIntegration.t()) :: token_state()
  def token_state(%VcsIntegration{token: token}) when is_binary(token) and token != "",
    do: :plaintext

  def token_state(%VcsIntegration{token_enc: enc}) when is_binary(enc) do
    case Keyring.decrypt(enc) do
      {:ok, _} -> :encrypted
      {:error, _} -> :unreadable
    end
  end

  def token_state(%VcsIntegration{}), do: :none

  @doc """
  Encrypts a new token when the changeset is saved (not while a form is validated).
  Without a usable key the token is saved in plaintext and any older encrypted value
  is dropped, so reads never return the previous token.
  """
  @spec put_encrypted(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def put_encrypted(changeset) do
    Ecto.Changeset.prepare_changes(changeset, fn prepared ->
      case Ecto.Changeset.get_change(prepared, :token) do
        token when is_binary(token) and token != "" -> store(prepared, token)
        _ -> prepared
      end
    end)
  end

  defp store(changeset, token) do
    case encrypt_verified(token) do
      {:ok, enc} ->
        changeset
        |> Ecto.Changeset.force_change(:token_enc, enc)
        |> Ecto.Changeset.force_change(:token, nil)

      {:error, reason} ->
        if reason != :missing, do: Logger.warning("VCS token saved in plaintext: #{reason}")
        Ecto.Changeset.force_change(changeset, :token_enc, nil)
    end
  end

  @doc """
  Encrypts an already stored token and removes its plaintext. The plaintext is only
  removed after the encrypted value has been decrypted back to the same token.
  """
  @spec encrypt_stored(VcsIntegration.t()) :: :ok | {:error, :missing | :invalid | :mismatch}
  def encrypt_stored(%VcsIntegration{id: id}) do
    Repo.transaction(fn ->
      row = Repo.one!(from(i in VcsIntegration, where: i.id == ^id, lock: "FOR UPDATE"))

      with :plaintext <- token_state(row),
           {:ok, enc} <- encrypt_verified(read(row)) do
        row |> Ecto.Changeset.change(token: nil, token_enc: enc) |> Repo.update!()
      else
        {:error, reason} -> Repo.rollback(reason)
        _nothing_to_encrypt -> :ok
      end
    end)
    |> case do
      {:ok, _} -> :ok
      error -> error
    end
  end

  defp encrypt_verified(token) do
    with :ok <- key_state(),
         :ok <- ensure_dek(),
         {:ok, enc} <- Keyring.encrypt(token),
         {:ok, ^token} <- Keyring.decrypt(enc) do
      {:ok, enc}
    else
      {:error, reason} when reason in [:missing, :invalid] -> {:error, reason}
      _ -> {:error, :mismatch}
    end
  end

  defp ensure_dek do
    case Keyring.ensure_active_dek() do
      :ok -> :ok
      {:error, :already_exists} -> :ok
      error -> error
    end
  end

  # Whether the configured key can be used, without creating anything.
  defp key_state do
    case Ravner.Crypto.KeyProvider.Env.master_key() do
      {:error, :missing_key} ->
        {:error, :missing}

      {:error, :invalid_key} ->
        {:error, :invalid}

      {:ok, _} ->
        case Keyring.active_dek() do
          {:error, :unwrap_failed} -> {:error, :mismatch}
          _ -> :ok
        end
    end
  end

  @doc "Whether a token saved now would be encrypted."
  @spec key_ready?() :: boolean()
  def key_ready?, do: key_state() == :ok

  @spec status() :: status()
  def status do
    with_token =
      from(i in VcsIntegration, where: not is_nil(i.token) or not is_nil(i.token_enc))

    plaintext? = Repo.exists?(from(i in VcsIntegration, where: not is_nil(i.token)))

    cond do
      not Repo.exists?(with_token) -> :no_tokens
      key_state() == {:error, :invalid} -> :invalid_key
      key_state() == {:error, :mismatch} -> :key_mismatch
      plaintext? and key_state() == {:error, :missing} -> :not_configured
      plaintext? -> :plaintext_stored
      key_state() == {:error, :missing} -> :unreadable
      true -> :encrypted
    end
  end
end
