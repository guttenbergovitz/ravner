defmodule Ravner.Notifications.RulesTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Governance.VersionActor
  alias Ravner.Notifications
  alias Ravner.Notifications.Rule

  describe "recommended defaults & governance lifecycle" do
    test "seeds all 9 recommended rules idempotently in canonical order" do
      rules = Notifications.list_rules()
      assert length(rules) == 9

      event_types = Enum.map(rules, & &1.event_type)

      assert event_types == [
               "uptime_down",
               "uptime_recovered",
               "secret_leak",
               "critical_cve",
               "high_cve",
               "ssl_expiry_urgent",
               "ssl_expiry_warning",
               "breach_finding",
               "domain_finding"
             ]

      # Calling again does not duplicate rows
      assert length(Notifications.list_rules()) == 9

      uptime_down = Notifications.get_rule_by_event_type(:uptime_down)
      assert uptime_down.enabled == false
      assert uptime_down.notify_functional_owners == true
      assert uptime_down.notify_business_owners == true
      assert uptime_down.business_escalation_minutes == 30
      assert uptime_down.cooldown_minutes == 15

      high_cve = Notifications.get_rule_by_event_type("high_cve")
      assert high_cve.notify_functional_owners == true
      assert high_cve.notify_business_owners == false
    end

    test "enforces Ash policies: only admins can modify rules and records VersionActor audit history" do
      admin = user_fixture(%{role: :admin})
      editor = user_fixture(%{role: :editor})
      viewer = user_fixture(%{role: :viewer})

      rule = Notifications.get_rule_by_event_type(:secret_leak)

      # Non-admins can read, but cannot update or toggle
      assert length(Notifications.list_rules(actor: viewer)) == 9

      assert {:error, %Ash.Error.Forbidden{}} =
               Notifications.toggle_rule(rule, false, actor: editor)

      assert {:error, %Ash.Error.Forbidden{}} =
               Notifications.toggle_rule(rule, false, actor: viewer)

      # Admin can toggle and update; audit trail records actor_id and actor email
      assert {:ok, on} = Notifications.toggle_rule(rule, true, actor: admin)
      assert {:ok, toggled} = Notifications.toggle_rule(on, false, actor: admin)
      assert toggled.enabled == false

      assert {:ok, updated} =
               Notifications.update_rule(
                 toggled,
                 %{cooldown_minutes: 120, channels: ["email", "slack", "telegram"]},
                 actor: admin
               )

      assert updated.cooldown_minutes == 120
      assert updated.channels == ["email", "slack", "telegram"]

      versions = Notifications.list_rule_versions(rule.id)
      assert length(versions) >= 3
      latest = hd(versions)
      assert latest.version_action_name == :update
      assert latest.actor_id == admin.id
      assert VersionActor.label(latest) == admin.email
    end

    test "validates allowed channels and rejects unsupported channel names" do
      admin = user_fixture(%{role: :admin})
      rule = Notifications.get_rule_by_event_type(:critical_cve)

      assert {:error, %Ash.Error.Invalid{}} =
               Notifications.update_rule(rule, %{channels: ["email", "fax"]}, actor: admin)
    end

    test "reset_rules_to_defaults restores customized rules and records reset_rule versions" do
      admin = user_fixture(%{role: :admin})
      rule = Notifications.get_rule_by_event_type(:uptime_down)

      {:ok, modified} =
        Notifications.update_rule(
          rule,
          %{enabled: false, business_escalation_minutes: 90, channels: ["email"]},
          actor: admin
        )

      assert modified.enabled == false
      assert modified.business_escalation_minutes == 90

      assert {:ok, restored_rules} = Notifications.reset_rules_to_defaults(actor: admin)
      assert length(restored_rules) == 9

      restored = Notifications.get_rule_by_event_type(:uptime_down)
      # Resetting must not switch alerting on
      assert restored.enabled == false
      assert restored.business_escalation_minutes == 30
      assert "slack" in restored.channels
      assert "telegram" in restored.channels

      latest_version = restored.id |> Notifications.list_rule_versions() |> hd()
      assert latest_version.version_action_name == :reset_rule
      assert latest_version.actor_id == admin.id
    end
  end

  describe "Rule metadata helpers" do
    test "exposes canonical event types and allowed channels" do
      assert "uptime_down" in Rule.event_types()
      assert "telegram" in Rule.allowed_channels()
    end
  end
end
