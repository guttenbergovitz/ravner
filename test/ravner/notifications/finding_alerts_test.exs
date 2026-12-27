defmodule Ravner.Notifications.FindingAlertsTest do
  use Ravner.DataCase, async: false
  use Oban.Testing, repo: Ravner.Repo

  import Ravner.AccountsFixtures

  alias Ravner.DomainsFixtures
  alias Ravner.Notifications
  alias Ravner.Notifications.Preview
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.FindingHistory
  alias Ravner.Workers.NotificationDispatchWorker

  setup do
    {:ok, domain: DomainsFixtures.domain_fixture(), admin: user_fixture(%{role: :admin})}
  end

  defp enable(admin) do
    rule = Notifications.get_rule_by_event_type(:domain_finding)
    {:ok, _} = Notifications.toggle_rule(rule, true, actor: admin)
  end

  defp scan(domain, titles) do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name,
        coverage: %{"mode" => "light", "phases" => %{"curated_probes" => %{"status" => "ok"}}}
      })

    for title <- titles do
      {:ok, _} =
        SecurityScans.create_finding(%{
          security_scan_id: scan.id,
          severity: "critical",
          title: title,
          target: domain.name,
          detail: %{"source" => "curated_probes", "path" => title}
        })
    end

    :ok = FindingHistory.record_domain_scan(scan)
  end

  defp alerts, do: all_enqueued(worker: NotificationDispatchWorker)

  test "announces a new problem once, never what was there at the first recording", ctx do
    enable(ctx.admin)

    Oban.Testing.with_testing_mode(:manual, fn ->
      scan(ctx.domain, ["/.git/config"])
      assert alerts() == []

      scan(ctx.domain, ["/.git/config", "/.env"])
      assert [%{args: %{"event_type" => "domain_finding", "payload" => payload}}] = alerts()
      assert payload["count"] == 1
      assert payload["title"] =~ "/.env"

      scan(ctx.domain, ["/.git/config", "/.env"])
      assert length(alerts()) == 1
    end)
  end

  test "sends nothing until an administrator switches the rule on", ctx do
    Oban.Testing.with_testing_mode(:manual, fn ->
      scan(ctx.domain, [])
      scan(ctx.domain, ["/.env"])
      assert alerts() == []
    end)
  end

  test "shows who would be reached and which domains reach nobody", ctx do
    rules = Notifications.list_rules()

    assert %{without_owner: [%{id: id}], unscheduled: [%{id: id}], unwatched: [%{id: id}]} =
             Preview.gaps(rules)

    assert id == ctx.domain.id

    preview = Preview.for_domain(ctx.domain.id, rules)
    finding = Enum.find(preview, &(&1.rule.event_type == "domain_finding"))
    assert finding.emails == [String.downcase(ctx.admin.email)]
  end

  test "a repository announces a new critical vulnerability to its rule", ctx do
    rule = Notifications.get_rule_by_event_type(:critical_cve)
    {:ok, _} = Notifications.toggle_rule(rule, true, actor: ctx.admin)
    suffix = System.unique_integer([:positive])

    {:ok, org} =
      Ravner.Inventory.create_organization(%{name: "fa-#{suffix}", slug: "fa-#{suffix}"},
        actor: ctx.admin
      )

    {:ok, project} =
      Ravner.Inventory.create_project(
        %{name: "fa-#{suffix}", slug: "fa-#{suffix}", organization_id: org.id},
        actor: ctx.admin
      )

    {:ok, repo} =
      Ravner.Inventory.create_project_repository(
        %{
          project_id: project.id,
          url: "https://bitbucket.org/t/fa-#{suffix}",
          provider: "bitbucket",
          external_id: "fa-#{suffix}",
          kind: "app"
        },
        actor: ctx.admin
      )

    Oban.Testing.with_testing_mode(:manual, fn ->
      :ok = FindingHistory.record_repository(repo)
      Ravner.RepoVulnFixtures.add_vuln!(repo.id, "critical")
      :ok = FindingHistory.record_repository(repo)

      assert [%{args: %{"event_type" => "critical_cve"}}] = alerts()
    end)
  end

  test "a policy webhook that is also an enabled ChatOps channel is not posted twice", ctx do
    url = "https://hooks.slack.com/services/T1/B2/SAME"

    {:ok, :saved} =
      Ravner.DeliverySettings.save_chatops_channel("slack", %{
        "enabled" => "true",
        "secret" => url
      })

    policy =
      Ravner.Repo.insert!(%Ravner.Uptime.NotificationPolicy{
        name: "global",
        scope: "global",
        enabled: true
      })

    Ravner.Repo.insert!(%Ravner.Uptime.NotificationRecipient{
      policy_id: policy.id,
      channels: "webhook",
      webhook_url: url
    })

    Oban.Testing.with_testing_mode(:manual, fn ->
      assert {:ok, [_]} = Notifications.dispatch_security_event(:secret_leak, %{})

      rule = Notifications.get_rule_by_event_type(:secret_leak)
      {:ok, _} = Notifications.toggle_rule(rule, true, actor: ctx.admin)

      assert {:ok, []} = Notifications.dispatch_security_event(:secret_leak, %{})
    end)
  end
end
