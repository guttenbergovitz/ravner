defmodule Ravner.Notifications.AudienceResolverTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.DeliverySettings
  alias Ravner.Domains
  alias Ravner.Inventory
  alias Ravner.Notifications

  defp build_ownership_graph do
    admin = user_fixture(%{role: :admin})
    opts = [actor: admin]

    {:ok, pm} =
      Inventory.create_person(
        %{
          first_name: "Paula",
          last_name: "Manager",
          email: "pm@acme.test",
          phone: "+48111222333"
        },
        opts
      )

    {:ok, po} =
      Inventory.create_person(
        %{
          first_name: "Peter",
          last_name: "Owner",
          email: "po@acme.test",
          phone: "+48444555666"
        },
        opts
      )

    {:ok, org_mgr} =
      Inventory.create_person(
        %{
          first_name: "Olga",
          last_name: "Director",
          email: "org.manager@acme.test",
          phone: "+48777888999"
        },
        opts
      )

    {:ok, brand_mgr} =
      Inventory.create_person(
        %{
          first_name: "Bruno",
          last_name: "Brand",
          email: "brand.manager@acme.test"
        },
        opts
      )

    {:ok, brand} =
      Inventory.create_brand(
        %{
          name: "Acme Global",
          slug: "acme-global-#{System.unique_integer([:positive])}",
          brand_manager_id: brand_mgr.id
        },
        opts
      )

    {:ok, org} =
      Inventory.create_organization(
        %{
          name: "Acme Europe",
          slug: "acme-europe-#{System.unique_integer([:positive])}",
          type: :internal,
          brand_id: brand.id,
          manager_id: org_mgr.id
        },
        opts
      )

    {:ok, project} =
      Inventory.create_project(
        %{
          name: "Acme Storefront",
          slug: "acme-storefront-#{System.unique_integer([:positive])}",
          organization_id: org.id,
          project_manager_id: pm.id,
          product_owner_id: po.id
        },
        opts
      )

    {:ok, domain} =
      Domains.create_domain(
        %{
          name: "shop-#{System.unique_integer([:positive])}.acme.test",
          project_id: project.id,
          organization_id: org.id,
          brand_id: brand.id
        },
        opts
      )

    %{domain: domain, project: project, admin: admin}
  end

  describe "resolve_audience/3" do
    test "separates functional and business owners and holds back delayed business escalation at :initial stage" do
      %{domain: domain} = build_ownership_graph()
      uptime_down = %{Notifications.get_rule_by_event_type(:uptime_down) | enabled: true}

      # Enable Slack and Telegram in DeliverySettings; leave Discord disabled
      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("slack", %{
                 "enabled" => "true",
                 "secret" => "https://hooks.slack.com/services/T1/B2/SEC"
               })

      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("telegram", %{
                 "enabled" => "true",
                 "secret" => "12345:BOT",
                 "chat_id" => "-1001"
               })

      initial = Notifications.resolve_audience(%{domain: domain}, uptime_down, stage: :initial)

      assert Enum.sort(initial.functional_emails) == ["pm@acme.test", "po@acme.test"]

      assert Enum.sort(initial.business_emails) == [
               "brand.manager@acme.test",
               "org.manager@acme.test"
             ]

      # Initial stage notifies functional owners immediately and defers business owners
      assert Enum.sort(initial.email_recipients) == ["pm@acme.test", "po@acme.test"]
      assert initial.business_escalation_pending? == true
      assert Enum.sort(initial.chatops_channels) == [:slack, :telegram]

      # Escalation stage includes business owners and skips duplicate ChatOps broadcast
      escalated =
        Notifications.resolve_audience(%{domain: domain}, uptime_down, stage: :escalation)

      assert Enum.sort(escalated.email_recipients) == [
               "brand.manager@acme.test",
               "org.manager@acme.test",
               "pm@acme.test",
               "po@acme.test"
             ]

      assert escalated.business_escalation_pending? == false
      assert escalated.chatops_channels == []
    end

    test "immediately notifies functional, business, and security admins for critical events" do
      %{project: project} = build_ownership_graph()
      admin = user_fixture(%{role: :admin, email: "secadmin@acme.test"})
      secret_rule = %{Notifications.get_rule_by_event_type(:secret_leak) | enabled: true}

      # Resolve from project_id alone (e.g. repository without direct domain_id)
      audience = Notifications.resolve_audience(%{project_id: project.id}, secret_rule)

      assert "pm@acme.test" in audience.email_recipients
      assert "po@acme.test" in audience.email_recipients
      assert "org.manager@acme.test" in audience.email_recipients
      assert "brand.manager@acme.test" in audience.email_recipients
      assert String.downcase(admin.email) in audience.email_recipients
      assert audience.business_escalation_pending? == false
    end

    test "returns empty dispatch lists when rule is disabled" do
      %{domain: domain} = build_ownership_graph()
      admin = user_fixture(%{role: :admin})
      rule = Notifications.get_rule_by_event_type(:high_cve)
      {:ok, disabled} = Notifications.toggle_rule(rule, false, actor: admin)

      audience = Notifications.resolve_audience(%{domain: domain}, disabled)

      assert audience.email_recipients == []
      assert audience.chatops_channels == []
      assert audience.sms_numbers == []
      assert audience.business_escalation_pending? == false
    end
  end
end
