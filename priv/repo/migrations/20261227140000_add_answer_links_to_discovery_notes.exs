defmodule Ravner.Repo.Migrations.AddAnswerLinksToDiscoveryNotes do
  use Ecto.Migration

  # One question for one person without an account. Only a hash of the token is stored.
  def change do
    alter table(:discovery_notes) do
      add :link_token_hash, :binary
      add :link_expires_at, :utc_datetime
      add :link_answered_at, :utc_datetime
      add :link_comment, :text
    end

    create unique_index(:discovery_notes, [:link_token_hash])
  end
end
