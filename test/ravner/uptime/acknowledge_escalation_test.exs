defmodule Ravner.Uptime.AcknowledgeEscalationTest do
  use Ravner.DataCase, async: false
  use Oban.Testing, repo: Ravner.Repo

  import Ravner.AccountsFixtures

  alias Ravner.Domains
  alias Ravner.Inventory
  alias Ravner.Notifications
  alias Ravner.Notifications.DeliveryLogs
  alias Ravner.Repo
  alias Ravner.Uptime
  alias Ravner.Uptime.DowntimeWindow
  alias Ravner.Workers.NotificationDispatchWorker

  defp build_domain_and_window do
    admin = user_fixture(%{role: :admin})
    opts = [actor: admin]

    {:ok, pm} =
      Inventory.create_person(%{first_name: "PM", last_name: "One", email: "pm@ack.test"}, opts)

    {:ok, biz} =
      Inventory.create_person(
        %{first_name: "Biz", last_name: "Owner", email: "biz@ack.test"},
        opts
      )

    {:ok, org} =
      Inventory.create_organization(
        %{
          name: "Ack Org #{System.unique_integer([:positive])}",
          slug: "ack-org-#{System.unique_integer([:positive])}",
          type: :internal,
          manager_id: biz.id
        },
        opts
      )

    {:ok, project} =
      Inventory.create_project(
        %{
          name: "Ack Proj #{System.unique_integer([:positive])}",
          slug: "ack-proj-#{System.unique_integer([:positive])}",
          organization_id: org.id,
          project_manager_id: pm.id
        },
        opts
      )

    {:ok, domain} =
      Domains.create_domain(
        %{
          name: "ack-#{System.unique_integer([:positive])}.example.test",
          project_id: project.id,
          organization_id: org.id
        },
        opts
      )

    window =
      %DowntimeWindow{
        domain_id: domain.id,
        started_at: DateTime.utc_now(:second),
        failure_threshold_used: 2
      }
      |> Repo.insert!()

    %{domain: domain, window: window, admin: admin}
  end

  describe "acknowledge_downtime_window/2 and escalation suppression" do
    test "acknowledging an active downtime window records actor and suppresses business escalation" do
      %{domain: domain, window: window, admin: admin} = build_domain_and_window()

      refute Uptime.downtime_window_acknowledged?(window.id)

      assert {:ok, acked} = Uptime.acknowledge_downtime_window(window.id, admin)
      assert acked.acknowledged_by_id == admin.id
      assert acked.acknowledged_at != nil
      assert Uptime.downtime_window_acknowledged?(window.id)

      # Escalation job skips dispatch and logs suppressed entry
      Oban.Testing.with_testing_mode(:manual, fn ->
        assert :ok =
                 perform_job(NotificationDispatchWorker, %{
                   "action" => "escalate",
                   "event_type" => "uptime_down",
                   "stage" => "escalation",
                   "domain_id" => domain.id,
                   "downtime_window_id" => window.id,
                   "payload" => %{"domain_name" => domain.name}
                 })

        refute_enqueued(worker: NotificationDispatchWorker)
      end)

      logs = DeliveryLogs.list_logs(channel: "escalation", status: "skipped")
      assert Enum.any?(logs, &(&1.recipient_summary =~ "acknowledged"))
    end

    test "unacknowledged downtime window proceeds with business-owner escalation" do
      %{domain: domain, window: window, admin: admin} = build_domain_and_window()
      rule = Notifications.get_rule_by_event_type(:uptime_down)
      {:ok, _} = Notifications.toggle_rule(rule, true, actor: admin)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert :ok =
                 perform_job(NotificationDispatchWorker, %{
                   "action" => "escalate",
                   "event_type" => "uptime_down",
                   "stage" => "escalation",
                   "domain_id" => domain.id,
                   "downtime_window_id" => window.id,
                   "payload" => %{"domain_name" => domain.name}
                 })

        assert_enqueued(
          worker: NotificationDispatchWorker,
          args: %{
            "channel" => "email",
            "event_type" => "uptime_down",
            "stage" => "escalation"
          }
        )
      end)
    end

    test "rejects acknowledging resolved or missing windows" do
      %{window: window, admin: admin} = build_domain_and_window()

      window
      |> Ecto.Changeset.change(ended_at: DateTime.utc_now(:second))
      |> Repo.update!()

      assert {:error, :already_resolved} = Uptime.acknowledge_downtime_window(window.id, admin)
      assert {:error, :not_found} = Uptime.acknowledge_downtime_window(999_999_999, admin)
      assert Uptime.downtime_window_acknowledged?(window.id)
    end
  end
end
