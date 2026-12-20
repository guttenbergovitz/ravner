defmodule Ravner.Release do
  @moduledoc """
  Release tasks invoked from the production OTP release, where Mix is not
  available. Used by `rel/overlays/bin/migrate`.
  """

  use Boundary, top_level?: true, deps: [Ravner]

  @app :ravner

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  @doc """
  Encrypts existing VCS tokens into `token_enc`. Creates the data key when none exists.
  Re-runnable: rows that already have an encrypted copy are skipped.

  Run in production as a one-off task, for example:

      bin/ravner eval "Ravner.Release.backfill_tokens()"

  Raises when `RAVNER_ENCRYPTION_KEY` is missing or invalid, or when the stored data key
  cannot be unwrapped with it.
  """
  def backfill_tokens do
    load_app()

    {:ok, result, _apps} =
      Ecto.Migrator.with_repo(hd(repos()), fn _repo ->
        case Ravner.Crypto.Keyring.ensure_active_dek() do
          {:error, :no_master_key} ->
            {:error, :no_master_key}

          _ok_or_already_exists ->
            Ravner.Crypto.Backfill.run()
        end
      end)

    case result do
      {:ok, %{encrypted: count}} ->
        IO.puts("token backfill: encrypted #{count} token(s)")
        :ok

      {:error, :no_master_key} ->
        raise "token backfill: RAVNER_ENCRYPTION_KEY is missing or not 32 base64-encoded bytes"

      {:error, reason} ->
        raise "token backfill refused: #{inspect(reason)}"
    end
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end
