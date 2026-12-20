defmodule Ravner.Repo.Migrations.AddEncryptedTokenStorage do
  use Ecto.Migration

  # encryption_keys holds data keys only in wrapped form (see Ravner.Crypto.KeyProvider).
  # token_enc is added next to the plaintext token: readers move over in a later step,
  # so nothing breaks while the backfill runs.
  def change do
    create table(:encryption_keys) do
      add :provider, :string, null: false
      add :wrapped_key, :binary, null: false
      add :active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    alter table(:vcs_integrations) do
      add :token_enc, :binary
    end
  end
end
