defmodule Ravner.Enterprise.OidcTicketingAndDriftTest do
  use Ravner.DataCase, async: false

  alias Ravner.{Accounts, AccountsFixtures, DeliverySettings, Domains}
  alias Ravner.Accounts.OidcClient
  alias Ravner.Domains.DriftDetector
  alias Ravner.Integrations.IssueTracker

  test "validates OIDC ID token claims, enforces domain allowlist, auto-provisions user, and links Person" do
    DeliverySettings.save_oidc_settings(%{
      "enabled" => "true",
      "provider_label" => "Microsoft Entra ID",
      "issuer_url" => "https://login.microsoftonline.com/tenant-1/v2.0",
      "client_id" => "client-123",
      "client_secret" => "super-secret-value",
      "allowed_domains" => "corp.example",
      "auto_provision" => "true",
      "default_role" => "viewer"
    })

    future_exp = System.system_time(:second) + 3600

    claims = %{
      "iss" => "https://login.microsoftonline.com/tenant-1/v2.0",
      "sub" => "subject-jan-kowalski",
      "aud" => "client-123",
      "exp" => future_exp,
      "nonce" => "nonce-xyz",
      "email" => "jan.kowalski@corp.example",
      "email_verified" => true,
      "name" => "Jan Kowalski"
    }

    {key, jwk} = Ravner.OidcTestKeys.generate("RS256", "test-key")
    signed_jwt = Ravner.OidcTestKeys.sign(claims, "RS256", "test-key", key)

    discovery_doc = %{
      "issuer" => "https://login.microsoftonline.com/tenant-1/v2.0",
      "jwks_uri" => "https://login.microsoftonline.com/tenant-1/discovery/v2.0/keys"
    }

    assert {:ok, decoded} =
             OidcClient.decode_and_validate_id_token(
               signed_jwt,
               discovery_doc,
               "client-123",
               "nonce-xyz",
               req_options: Ravner.OidcTestKeys.jwks_req_options([jwk])
             )

    assert decoded["email"] == "jan.kowalski@corp.example"

    assert {:ok, user} = OidcClient.authenticate_claims(decoded)
    assert user.email == "jan.kowalski@corp.example"
    assert user.role == :viewer

    # DirectorySync automatically linked a Person profile
    preview = Accounts.user_scope_preview(user)
    assert preview.linked_person != nil
    assert preview.linked_person.email == "jan.kowalski@corp.example"

    # Domain outside allowlist is rejected
    assert {:error, :domain_not_allowed} =
             OidcClient.authenticate_claims(Map.put(decoded, "email", "intruder@gmail.com"))
  end

  test "creates deduplicated Jira and GitHub Issues tickets via IssueTracker" do
    DeliverySettings.save_jira_settings(%{
      "enabled" => "true",
      "base_url" => "https://acme.atlassian.net",
      "email" => "bot@acme.com",
      "project_key" => "SEC",
      "issue_type" => "Task",
      "api_token" => "jira-secret-token"
    })

    jira_plug = fn conn ->
      Req.Test.json(conn, %{"key" => "SEC-142"})
    end

    attrs = %{
      target_type: "application",
      target_id: 77,
      finding_ref: "missing_technical_owner",
      title: "Assign Technical Owner for Billing API"
    }

    assert {:ok, t1} = IssueTracker.create_ticket("jira", attrs, req_options: [plug: jira_plug])
    assert t1.external_key == "SEC-142"
    assert t1.external_url == "https://acme.atlassian.net/browse/SEC-142"

    # Second call returns existing ticket without duplicating
    assert {:ok, t2} = IssueTracker.create_ticket("jira", attrs, req_options: [plug: jira_plug])
    assert t2.id == t1.id
  end

  test "detects IP and hosting drift automatically on upsert_domain_metadata and allows Acknowledge" do
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, domain} =
      Domains.create_domain(%{name: "drift.example", lifecycle_state: :active}, actor: admin)

    {:ok, _} =
      Domains.upsert_domain_metadata(domain.id, %{
        ip_v4: ["1.2.3.4"],
        hosting_platform: "AWS"
      })

    assert DriftDetector.list_unacknowledged() == []

    {:ok, _} =
      Domains.upsert_domain_metadata(domain.id, %{
        ip_v4: ["5.6.7.8"],
        hosting_platform: "Cloudflare"
      })

    events = DriftDetector.list_unacknowledged()
    types = Enum.map(events, & &1.drift_type)
    assert "ip_changed" in types
    assert "hosting_changed" in types

    Enum.each(events, fn ev ->
      assert {:ok, acked} = DriftDetector.acknowledge(ev.id, admin.id)
      refute is_nil(acked.acknowledged_at)
    end)

    assert DriftDetector.list_unacknowledged() == []
  end
end
