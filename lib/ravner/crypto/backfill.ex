defmodule Ravner.Crypto.Backfill do
  @moduledoc """
  Fills `vcs_integrations.token_enc` from the plaintext `token` for rows that do not have
  an encrypted copy yet. The plaintext column is left in place: readers switch in a later
  step, so this run changes no behaviour.

  Safe to re-run: it only touches rows with `token_enc` still empty. Does nothing and
  returns `{:error, :no_key}` when no data key is available.
  """

  import Ecto.Query

  alias Ravner.Crypto.Keyring
  alias Ravner.Integrations.VcsIntegration
  alias Ravner.Repo

  @spec run() :: {:ok, %{encrypted: non_neg_integer()}} | {:error, :no_key | :unwrap_failed}
  def run do
    case Keyring.active_dek() do
      {:error, reason} ->
        {:error, reason}

      {:ok, dek} ->
        count =
          VcsIntegration
          |> where([i], not is_nil(i.token) and is_nil(i.token_enc))
          |> Repo.all()
          |> Enum.reduce(0, fn integration, acc ->
            encrypted = Ravner.Crypto.Cipher.encrypt(integration.token, dek)

            integration
            |> Ecto.Changeset.change(token_enc: encrypted)
            |> Repo.update!()

            acc + 1
          end)

        {:ok, %{encrypted: count}}
    end
  end
end
