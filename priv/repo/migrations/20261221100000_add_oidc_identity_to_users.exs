defmodule Ravner.Repo.Migrations.AddOidcIdentityToUsers do
  use Ecto.Migration

  # The IdP identity (issuer, subject) an account is bound to. Email alone is not
  # an identity: a provider can reassign an address, so login matches on this pair.
  def change do
    alter table(:users) do
      add :oidc_issuer, :string
      add :oidc_subject, :string
    end

    create unique_index(:users, [:oidc_issuer, :oidc_subject],
             where: "oidc_subject IS NOT NULL",
             name: :users_oidc_identity_index
           )
  end
end
