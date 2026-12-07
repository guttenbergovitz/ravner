defmodule Ravner.Notifications.ChatOpsMentionsTest do
  use Ravner.DataCase, async: false

  alias Ravner.{AccountsFixtures, Inventory}
  alias Ravner.Notifications.{AudienceResolver, Rule, TelegramDispatcher, WebhookDispatcher}

  test "resolves Teams, Slack, and Telegram handles from technical_owner and formats native mentions" do
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, brand} =
      Inventory.create_brand(%{name: "MentionBrand", slug: "mention-brand"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "MentionOrg", slug: "mention-org", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "MentionProj", slug: "mention-proj", organization_id: org.id},
        actor: admin
      )

    {:ok, owner} =
      Inventory.create_person(
        %{
          first_name: "Adam",
          last_name: "Nowak",
          email: "adam.nowak@example.com",
          teams_handle: "adam.nowak@corp.example",
          slack_handle: "U01234567",
          telegram_handle: "adamnowak"
        },
        actor: admin
      )

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/payments-api",
          kind: "api",
          provider: "github",
          project_id: project.id,
          technical_owner_id: owner.id
        },
        actor: admin
      )

    rule = %Rule{
      event_type: "secret_leak",
      enabled: true,
      channels: ["slack", "teams", "telegram"],
      notify_functional_owners: true,
      notify_business_owners: false,
      notify_security_admins: false,
      business_escalation_minutes: 0
    }

    audience = AudienceResolver.resolve(%{project_repository_id: repo.id}, rule)
    assert audience.teams_handles == ["adam.nowak@corp.example"]
    assert audience.slack_handles == ["U01234567"]
    assert audience.telegram_handles == ["adamnowak"]
    assert audience.owner_labels == ["Adam Nowak"]

    payload = %{
      "domain_name" => "payments.example.com",
      "teams_handles" => audience.teams_handles,
      "slack_handles" => audience.slack_handles,
      "telegram_handles" => audience.telegram_handles,
      "owner_labels" => audience.owner_labels
    }

    slack_payload = WebhookDispatcher.format_payload(:slack, "secret_leak", payload)
    assert Jason.encode!(slack_payload) =~ "<@U01234567>"

    teams_payload = WebhookDispatcher.format_payload(:teams, "secret_leak", payload)
    card = hd(teams_payload["attachments"])["content"]

    assert [%{"type" => "mention", "text" => "<at>adam.nowak@corp.example</at>"}] =
             card["msteams"]["entities"]

    tg_msg = TelegramDispatcher.format_message("secret_leak", payload)
    assert tg_msg =~ "<b>Assigned:</b> @adamnowak"
  end
end
