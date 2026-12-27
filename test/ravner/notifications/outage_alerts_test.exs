defmodule Ravner.Notifications.OutageAlertsTest do
  use Ravner.DataCase, async: false
  use Oban.Testing, repo: Ravner.Repo

  import Ravner.AccountsFixtures
  import Swoosh.TestAssertions

  alias Ravner.{BreachFindingCtx, Domains, Inventory, Notifications, Uptime}
  alias Ravner.Notifications.{DeliveryLogs, FindingAlerts}
  alias Ravner.Uptime.{DowntimeWindow, NotificationPolicy, NotificationRecipient}
  alias Ravner.Workers.{NotificationDispatchWorker, UptimeNotificationWorker}

  setup do
    admin = user_fixture(%{role: :admin})
    opts = [actor: admin]
    n = System.unique_integer([:positive])

    {:ok, pm} =
      Inventory.create_person(%{first_name: "P", last_name: "M", email: "pm@out.test"}, opts)

    {:ok, biz} =
      Inventory.create_person(%{first_name: "B", last_name: "O", email: "biz@out.test"}, opts)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "Out #{n}", slug: "out-#{n}", type: :internal, manager_id: biz.id},
        opts
      )

    {:ok, project} =
      Inventory.create_project(
        %{
          name: "Out #{n}",
          slug: "out-#{n}",
          organization_id: org.id,
          project_manager_id: pm.id
        },
        opts
      )

    {:ok, domain} =
      Domains.create_domain(
        %{name: "out-#{n}.example.test", project_id: project.id, organization_id: org.id},
        opts
      )

    for event <- ~w(uptime_down uptime_recovered breach_finding) do
      {:ok, _} =
        event |> Notifications.get_rule_by_event_type() |> Notifications.toggle_rule(true, opts)
    end

    # Creating people and users may send mail of its own.
    flush_emails()
    %{domain: domain, admin: admin}
  end

  defp flush_emails do
    receive do
      {:email, _} -> flush_emails()
    after
      0 -> :ok
    end
  end

  defp window(domain, attrs \\ %{}) do
    Repo.insert!(
      struct!(
        %DowntimeWindow{domain_id: domain.id, started_at: DateTime.utc_now(:second)},
        attrs
      )
    )
  end

  defp close(window) do
    window
    |> Ecto.Changeset.change(ended_at: DateTime.utc_now(:second), duration_seconds: 60)
    |> Repo.update!()
  end

  defp policy_recipients(emails) do
    policy = Repo.insert!(%NotificationPolicy{name: "All", scope: "global"})

    for email <- emails,
        do:
          Repo.insert!(%NotificationRecipient{
            policy_id: policy.id,
            email: email,
            channels: "email"
          })
  end

  defp run(event, window, extra \\ %{}) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      args = %{event: event, downtime_window_id: window.id, domain_id: window.domain_id}
      assert :ok = perform_job(UptimeNotificationWorker, Map.merge(args, extra))
    end)
  end

  defp emails_queued(event) do
    for %{args: %{"channel" => "email", "event_type" => ^event} = args} <-
          all_enqueued(worker: NotificationDispatchWorker),
        do: args["recipients"]
  end

  defp sent(domain, attrs) do
    {:ok, log} =
      %{
        event_type: "uptime_down",
        channel: "email",
        status: "sent",
        domain_id: domain.id,
        dedup_key: "uptime:#{domain.id}"
      }
      |> Map.merge(attrs)
      |> DeliveryLogs.record()

    log
  end

  test "owners are told at once, business owners later, and a policy does not repeat it", %{
    domain: domain
  } do
    policy_recipients(["PM@out.test", "other@out.test"])
    window = window(domain)
    run("incident_open", window)

    assert emails_queued("uptime_down") == [["pm@out.test"]]

    assert_enqueued(
      worker: NotificationDispatchWorker,
      args: %{"action" => "escalate", "downtime_window_id" => window.id}
    )

    assert_email_sent(to: "other@out.test")
    refute_email_sent()
  end

  test "with the rule off only the policy sends", %{domain: domain, admin: admin} do
    rule = Notifications.get_rule_by_event_type("uptime_down")
    {:ok, _} = Notifications.toggle_rule(rule, false, actor: admin)
    policy_recipients(["pm@out.test"])
    run("incident_open", window(domain))

    assert emails_queued("uptime_down") == []
    assert_email_sent(to: "pm@out.test")
  end

  test "a site that goes down again is announced after the cooldown if it stays down", %{
    domain: domain
  } do
    earlier = sent(domain, %{})
    window = window(domain)
    run("incident_open", window)

    assert emails_queued("uptime_down") == []
    refute_enqueued(worker: NotificationDispatchWorker, args: %{"action" => "escalate"})

    assert_enqueued(
      worker: UptimeNotificationWorker,
      args: %{"downtime_window_id" => window.id, "postponed" => true}
    )

    earlier
    |> Ecto.Changeset.change(
      inserted_at: DateTime.add(DateTime.utc_now(:second), -16 * 60, :second)
    )
    |> Repo.update!()

    run("incident_open", window, %{postponed: true})
    assert emails_queued("uptime_down") == [["pm@out.test"]]
    assert_enqueued(worker: NotificationDispatchWorker, args: %{"action" => "escalate"})
  end

  test "a short repeated outage is not announced, and neither is its end", %{domain: domain} do
    sent(domain, %{})
    window = window(domain)
    run("incident_open", window)
    window = close(window)
    run("incident_open", window, %{postponed: true})
    run("incident_resolved", window)

    assert emails_queued("uptime_down") == []
    assert emails_queued("uptime_recovered") == []
  end

  test "an acknowledged outage is not announced after the cooldown", %{
    domain: domain,
    admin: admin
  } do
    window = window(domain)
    {:ok, _} = Uptime.acknowledge_downtime_window(window.id, admin)
    run("incident_open", window, %{postponed: true})

    assert emails_queued("uptime_down") == []
  end

  test "business owners hear about the end only when they heard about the outage", %{
    domain: domain
  } do
    first = domain |> window() |> close()
    run("incident_resolved", first)
    assert emails_queued("uptime_recovered") == [["pm@out.test"]]

    second = domain |> window() |> close()
    sent(domain, %{stage: "escalation"})
    run("incident_resolved", second)
    assert ["pm@out.test", "biz@out.test"] in emails_queued("uptime_recovered")
  end

  test "the escalation says that nobody has acknowledged the outage", %{domain: domain} do
    window = window(domain)

    assert :ok =
             perform_job(NotificationDispatchWorker, %{
               "action" => "escalate",
               "event_type" => "uptime_down",
               "domain_id" => domain.id,
               "downtime_window_id" => window.id,
               "payload" => %{"domain_name" => domain.name, "title" => "Not responding."}
             })

    assert_email_sent(fn email ->
      assert email.subject =~ "Site down"
      assert email.text_body =~ "Nobody has acknowledged this outage yet. Not responding."
    end)
  end

  test "a breach lookup counts as new only when more accounts leaked", %{domain: domain} do
    detail = %{"employees_count" => 3, "users_count" => 9}
    assert BreachFindingCtx.grown?(domain.name, detail)

    {:ok, _} =
      BreachFindingCtx.upsert_finding(%{
        domain: domain.name,
        title: "HOT 3 leaked",
        severity: "critical",
        source: "hudson_rock",
        detail: detail
      })

    refute BreachFindingCtx.grown?(domain.name, %{detail | "users_count" => 12})
    assert BreachFindingCtx.grown?(domain.name, %{detail | "employees_count" => 4})

    Oban.Testing.with_testing_mode(:manual, fn ->
      FindingAlerts.breach(domain.id, domain.name, [%{title: "4 leaked", detail: detail}])
      assert [recipients] = emails_queued("breach_finding")
      assert "pm@out.test" in recipients and "biz@out.test" in recipients
    end)
  end
end
