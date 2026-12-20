defmodule Ravner.Accounts.OidcIdentityBindingTest do
  use Ravner.DataCase, async: false

  alias Ravner.{AccountsFixtures, DeliverySettings, Repo}
  alias Ravner.Accounts.{OidcClient, User}

  @issuer "https://login.example.test/tenant-1"

  setup do
    DeliverySettings.save_oidc_settings(%{
      "enabled" => "true",
      "provider_label" => "Test IdP",
      "issuer_url" => @issuer,
      "client_id" => "client-123",
      "client_secret" => "secret",
      "allowed_domains" => "corp.example",
      "auto_provision" => "true",
      "default_role" => "viewer"
    })

    :ok
  end

  defp claims(overrides \\ %{}) do
    Map.merge(
      %{
        "iss" => @issuer,
        "sub" => "subject-jan",
        "email" => "jan@corp.example",
        "email_verified" => true,
        "name" => "Jan"
      },
      overrides
    )
  end

  test "refuses claims without a verified email" do
    assert {:error, :email_not_verified} =
             OidcClient.authenticate_claims(claims(%{"email_verified" => false}))

    assert {:error, :email_not_verified} =
             OidcClient.authenticate_claims(Map.delete(claims(), "email_verified"))
  end

  test "refuses claims without a subject" do
    assert {:error, :missing_subject_claim} =
             OidcClient.authenticate_claims(Map.delete(claims(), "sub"))
  end

  test "binds an unbound existing account on first login and reuses it by subject" do
    user = AccountsFixtures.user_fixture(%{email: "jan@corp.example", role: :editor})
    assert Repo.get!(User, user.id).oidc_subject == nil

    assert {:ok, logged_in} = OidcClient.authenticate_claims(claims())
    assert logged_in.id == user.id
    bound = Repo.get!(User, user.id)
    assert bound.oidc_issuer == @issuer
    assert bound.oidc_subject == "subject-jan"

    # Same subject, email changed at the provider: still the same account.
    assert {:ok, again} =
             OidcClient.authenticate_claims(claims(%{"email" => "jan.new@corp.example"}))

    assert again.id == user.id
  end

  test "refuses an account already bound to a different subject" do
    user = AccountsFixtures.user_fixture(%{email: "jan@corp.example", role: :editor})

    user
    |> Ecto.Changeset.change(oidc_issuer: @issuer, oidc_subject: "someone-else")
    |> Repo.update!()

    assert {:error, :identity_mismatch} = OidcClient.authenticate_claims(claims())
  end

  test "auto-provisioning is refused when no domain allowlist is configured" do
    DeliverySettings.save_oidc_settings(%{
      "enabled" => "true",
      "provider_label" => "Test IdP",
      "issuer_url" => @issuer,
      "client_id" => "client-123",
      "client_secret" => "secret",
      "allowed_domains" => "",
      "auto_provision" => "true",
      "default_role" => "viewer"
    })

    assert {:error, :auto_provision_requires_allowlist} =
             OidcClient.authenticate_claims(claims())

    refute Repo.get_by(User, email: "jan@corp.example")
  end

  test "auto-provisioned account records its identity" do
    assert {:ok, user} = OidcClient.authenticate_claims(claims())
    stored = Repo.get!(User, user.id)
    assert stored.oidc_issuer == @issuer
    assert stored.oidc_subject == "subject-jan"
  end
end
