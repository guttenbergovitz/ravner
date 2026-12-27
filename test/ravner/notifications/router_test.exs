defmodule Ravner.Notifications.RouterTest do
  use Ravner.DataCase, async: false
  use Oban.Testing, repo: Ravner.Repo

  import Ravner.AccountsFixtures

  alias Ravner.DeliverySettings
  alias Ravner.Domains
  alias Ravner.Inventory
  alias Ravner.Notifications
  alias Ravner.Notifications.DeliveryLogs
  alias Ravner.Workers.NotificationDispatchWorker

  defp build_domain_with_owners do
    admin = user_fixture(%{role: :admin})
    opts = [actor: admin]

    {:ok, pm} =
      Inventory.create_person(
        %{first_name: "Anna", last_name: "PM", email: "pm@router.test"},
        opts
      )

    {:ok, org_mgr} =
      Inventory.create_person(
        %{first_name: "Marek", last_name: "Biz", email: "biz@router.test"},
        opts
      )

    {:ok, org} =
      Inventory.create_organization(
        %{
          name: "Router Org #{System.unique_integer([:positive])}",
          slug: "router-org-#{System.unique_integer([:positive])}",
          type: :internal,
          manager_id: org_mgr.id
        },
        opts
      )

    {:ok, project} =
      Inventory.create_project(
        %{
          name: "Router Proj #{System.unique_integer([:positive])}",
          slug: "router-proj-#{System.unique_integer([:positive])}",
          organization_id: org.id,
          project_manager_id: pm.id
        },
        opts
      )

    {:ok, domain} =
      Domains.create_domain(
        %{
          name: "app-#{System.unique_integer([:positive])}.router.test",
          project_id: project.id,
          organization_id: org.id
        },
        opts
      )

    %{domain: domain, admin: admin}
  end

  describe "Notifications.route_event/4 & NotificationDispatchWorker" do
    test "enqueues email, enabled ChatOps, and delayed business escalation jobs for uptime_down" do
      %{domain: domain, admin: admin} = build_domain_with_owners()
      rule = Notifications.get_rule_by_event_type(:uptime_down)
      {:ok, _} = Notifications.toggle_rule(rule, true, actor: admin)

      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("slack", %{
                 "enabled" => "true",
                 "secret" => "https://hooks.slack.com/services/T1/B2/ROUTER"
               })

      payload = %{
        domain_id: domain.id,
        domain_name: domain.name,
        message: "HTTP 503 Service Unavailable",
        dedup_key: "uptime:#{domain.id}:down"
      }

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert {:ok, result} =
                 Notifications.route_event(:uptime_down, %{domain: domain}, payload)

        assert result.status == :dispatched
        assert result.escalation_scheduled? == true
        assert length(result.jobs) == 3

        assert_enqueued(
          worker: NotificationDispatchWorker,
          args: %{
            "channel" => "email",
            "event_type" => "uptime_down",
            "recipients" => ["pm@router.test"]
          }
        )

        assert_enqueued(
          worker: NotificationDispatchWorker,
          args: %{"channel" => "slack", "event_type" => "uptime_down"}
        )

        assert_enqueued(
          worker: NotificationDispatchWorker,
          args: %{"action" => "escalate", "event_type" => "uptime_down", "stage" => "escalation"}
        )
      end)
    end

    test "records delivery logs when worker executes email and suppresses duplicates within cooldown" do
      %{domain: domain, admin: admin} = build_domain_with_owners()
      dedup_key = "ssl:#{domain.id}:urgent"
      rule = Notifications.get_rule_by_event_type(:ssl_expiry_urgent)
      {:ok, _} = Notifications.toggle_rule(rule, true, actor: admin)

      assert :ok =
               perform_job(NotificationDispatchWorker, %{
                 "channel" => "email",
                 "event_type" => "ssl_expiry_urgent",
                 "stage" => "initial",
                 "dedup_key" => dedup_key,
                 "domain_id" => domain.id,
                 "recipients" => ["pm@router.test"],
                 "payload" => %{"domain_name" => domain.name, "days_remaining" => 3}
               })

      logs = Notifications.list_delivery_logs(channel: "email", status: "sent")
      assert Enum.any?(logs, &(&1.dedup_key == dedup_key and &1.status == "sent"))

      # Immediate re-routing with the same dedup_key is suppressed by cooldown
      assert {:ok, %{status: :cooldown_skipped, jobs: []}} =
               Notifications.route_event(
                 :ssl_expiry_urgent,
                 %{domain: domain},
                 %{domain_id: domain.id, domain_name: domain.name, dedup_key: dedup_key}
               )
    end

    test "dispatches Telegram worker job and logs sent status" do
      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("telegram", %{
                 "enabled" => "true",
                 "secret" => "55555:TGTOKEN",
                 "chat_id" => "-100888"
               })

      prev = Application.get_env(:ravner, :telegram_req_options)

      plug = fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, Jason.encode!(%{"ok" => true}))
      end

      Application.put_env(:ravner, :telegram_req_options, plug: plug, retry: false)

      on_exit(fn ->
        if prev,
          do: Application.put_env(:ravner, :telegram_req_options, prev),
          else: Application.delete_env(:ravner, :telegram_req_options)
      end)

      assert :ok =
               perform_job(NotificationDispatchWorker, %{
                 "channel" => "telegram",
                 "event_type" => "secret_leak",
                 "stage" => "initial",
                 "dedup_key" => "secret:tg:1",
                 "payload" => %{"repository_name" => "acme/web", "rule_name" => "aws-key"}
               })

      assert [log | _] = DeliveryLogs.list_logs(channel: "telegram", status: "sent")
      assert log.event_type == "secret_leak"
      assert log.recipient_summary =~ "-100888"
    end

    test "skips dispatch when rule is disabled" do
      %{domain: domain, admin: admin} = build_domain_with_owners()
      rule = Notifications.get_rule_by_event_type(:high_cve)
      {:ok, _} = Notifications.toggle_rule(rule, false, actor: admin)

      assert {:ok, %{status: :disabled, jobs: []}} =
               Notifications.route_event(:high_cve, %{domain: domain}, %{domain_id: domain.id})
    end
  end
end
