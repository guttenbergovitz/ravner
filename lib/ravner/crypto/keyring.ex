defmodule Ravner.Crypto.Keyring do
  @moduledoc """
  The active data key, unwrapped with the configured provider.

  No key is created or read unless the provider has its key material. Without it
  every function returns `{:error, :no_key}`, and callers keep the existing plaintext
  behaviour: the application still starts and still works.
  """

  import Ecto.Query

  alias Ravner.Crypto.Cipher
  alias Ravner.Crypto.KeyProvider.Env
  alias Ravner.Repo

  defmodule Key do
    @moduledoc false
    use Ecto.Schema

    schema "encryption_keys" do
      field :provider, :string
      field :wrapped_key, :binary
      field :active, :boolean, default: true

      timestamps(type: :utc_datetime)
    end
  end

  @doc "Returns the active data key, or `{:error, :no_key}` when it cannot be loaded."
  @spec active_dek() :: {:ok, binary()} | {:error, :no_key | :unwrap_failed}
  def active_dek do
    case Repo.one(from(k in Key, where: k.active == true, order_by: [desc: k.id], limit: 1)) do
      nil -> {:error, :no_key}
      %Key{provider: "env", wrapped_key: wrapped} -> unwrap(Env, wrapped)
      %Key{} -> {:error, :no_key}
    end
  end

  @doc """
  Creates the first data key, wrapped with the environment provider. Does nothing when
  a key already exists or the master key is not configured.
  """
  @spec ensure_active_dek() :: :ok | {:error, :no_master_key | :already_exists | :unwrap_failed}
  def ensure_active_dek do
    # Locked, so two first writes cannot create two data keys: only the newest is read,
    # and a token encrypted under the other one would be lost.
    {:ok, result} =
      Repo.transaction(fn ->
        Repo.query!("SELECT pg_advisory_xact_lock(hashtext('ravner:dek'))")
        do_ensure_active_dek()
      end)

    result
  end

  defp do_ensure_active_dek do
    case active_dek() do
      {:ok, _} ->
        {:error, :already_exists}

      # A stored key that does not unwrap with the current master key is NOT replaced:
      # a new data key would silently orphan every existing encrypted copy.
      {:error, :unwrap_failed} ->
        {:error, :unwrap_failed}

      {:error, :no_key} ->
        if Repo.exists?(Key) do
          {:error, :already_exists}
        else
          create_first_dek()
        end
    end
  end

  defp create_first_dek do
    dek = :crypto.strong_rand_bytes(32)

    case Env.wrap(dek) do
      {:ok, wrapped} ->
        %Key{}
        |> Ecto.Changeset.change(provider: "env", wrapped_key: wrapped, active: true)
        |> Repo.insert!()

        :ok

      {:error, _} ->
        {:error, :no_master_key}
    end
  end

  @doc "Encrypts a value with the active key, or returns `{:error, :no_key}`."
  @spec encrypt(binary()) :: {:ok, binary()} | {:error, :no_key | :unwrap_failed}
  def encrypt(plaintext) do
    with {:ok, dek} <- active_dek(), do: {:ok, Cipher.encrypt(plaintext, dek)}
  end

  @doc "Decrypts a value with the active key."
  @spec decrypt(binary()) :: {:ok, binary()} | {:error, term()}
  def decrypt(ciphertext) do
    with {:ok, dek} <- active_dek(), do: Cipher.decrypt(ciphertext, dek)
  end

  defp unwrap(provider, wrapped) do
    case provider.unwrap(wrapped) do
      {:ok, dek} when byte_size(dek) == 32 -> {:ok, dek}
      _ -> {:error, :unwrap_failed}
    end
  end
end
