defmodule Ravner.Notifications do
  @moduledoc """
  Unified notification and alerting facade for security vulnerabilities,
  credential leaks, SSL expiration warnings, and multi-channel chatops.
  """

  import Ecto.Query
  require Logger

  alias Ravner.DeliverySettings

  alias Ravner.Notifications.{
    AudienceResolver,
    DeliveryLog,
    DeliveryLogs,
    Router,
    Rule,
    Rules,
    TelegramDispatcher,
    WebhookDispatcher
  }

  alias Ravner.Repo
  alias Ravner.Uptime.{NotificationPolicy, NotificationRecipient}
  alias Ravner.Workers.WebhookNotificationWorker

  @doc """
  Lists all configurable notification rules in canonical order (seeding recommended defaults if missing).
  """
  @spec list_rules(keyword()) :: [Rule.t()]
  defdelegate list_rules(opts \\ []), to: Rules

  @doc """
  Returns the notification rule for a specific event type.
  """
  @spec get_rule_by_event_type(String.t() | atom(), keyword()) :: Rule.t() | nil
  defdelegate get_rule_by_event_type(event_type, opts \\ []), to: Rules

  @doc """
  Updates a notification rule via Ash with actor attribution.
  """
  @spec update_rule(Rule.t(), map(), keyword()) :: {:ok, Rule.t()} | {:error, term()}
  defdelegate update_rule(rule, attrs, opts \\ []), to: Rules

  @doc """
  Enables or disables a notification rule via the explicit `:toggle_enabled` action.
  """
  @spec toggle_rule(Rule.t(), boolean(), keyword()) :: {:ok, Rule.t()} | {:error, term()}
  defdelegate toggle_rule(rule, enabled, opts \\ []), to: Rules

  @doc """
  Resets all notification rules to their recommended healthy defaults with actor attribution.
  """
  @spec reset_rules_to_defaults(keyword()) :: {:ok, [Rule.t()]} | {:error, term()}
  defdelegate reset_rules_to_defaults(opts \\ []), to: Rules, as: :reset_to_defaults

  @doc """
  Lists `AshPaperTrail` audit versions for a notification rule with `:actor` loaded.
  """
  @spec list_rule_versions(integer(), keyword()) :: [map()]
  defdelegate list_rule_versions(rule_id, opts \\ []), to: Rules

  @doc """
  Resolves functional owners, business owners, security admins, and enabled ChatOps channels
  for the given event context and notification rule.
  """
  @spec resolve_audience(map(), Rule.t(), keyword()) :: AudienceResolver.resolved_audience()
  defdelegate resolve_audience(context, rule, opts \\ []), to: AudienceResolver, as: :resolve

  @doc """
  Routes an event through its configured `NotificationRule`, applies cooldown suppression,
  resolves functional/business owners and enabled ChatOps channels, and enqueues Oban jobs.
  """
  @spec route_event(atom() | String.t(), map(), map(), keyword()) :: {:ok, Router.route_result()}
  defdelegate route_event(event_type, context, payload, opts \\ []), to: Router

  @doc """
  Lists recent notification delivery logs, newest first.
  """
  @spec list_delivery_logs(keyword()) :: [DeliveryLog.t()]
  defdelegate list_delivery_logs(opts \\ []), to: DeliveryLogs, as: :list_logs

  @doc """
  Dispatches a security event alert to all relevant notification policy recipients
  via the Oban `:notifications` queue.
  """
  @spec dispatch_security_event(atom() | String.t(), map(), keyword()) ::
          {:ok, [Oban.Job.t()]} | {:error, term()}
  def dispatch_security_event(event_type, payload, _opts \\ []) do
    domain_id = Map.get(payload, :domain_id) || Map.get(payload, "domain_id")
    recipients = resolve_alert_recipients(domain_id)

    event_str = to_string(event_type)
    covered = chatops_urls_for(event_str, payload)

    webhook_recipients =
      Enum.filter(recipients, fn r ->
        (r.channels in ["webhook", "all"] or not is_nil(r.webhook_url)) and
          is_binary(r.webhook_url) and r.webhook_url != "" and r.webhook_url not in covered
      end)

    jobs =
      for r <- webhook_recipients do
        dedup_key = Map.get(payload, :dedup_key) || Map.get(payload, "dedup_key")

        args =
          %{
            "recipient_id" => r.id,
            "event_type" => event_str,
            "payload" => payload
          }
          |> maybe_put_dedup_key(dedup_key)

        job_opts =
          if dedup_key do
            [
              unique: [
                fields: [:args, :queue, :worker],
                period: 3600,
                keys: [:event_type, :dedup_key, :recipient_id],
                states: [:available, :scheduled, :executing, :retryable]
              ]
            ]
          else
            []
          end

        job =
          args
          |> WebhookNotificationWorker.new(job_opts)
          |> Oban.insert()

        case job do
          {:ok, j} ->
            j

          {:error, reason} ->
            Logger.warning("Failed to enqueue webhook notification: #{inspect(reason)}")
            nil
        end
      end
      |> Enum.reject(&is_nil/1)

    {:ok, jobs}
  end

  @doc """
  Dispatches an alert when critical CVEs are identified in repository dependencies.
  """
  @spec dispatch_critical_vulnerabilities(map(), [map()], keyword()) ::
          {:ok, [Oban.Job.t()]} | {:error, term()}
  def dispatch_critical_vulnerabilities(repo, vulnerability_attrs, opts \\ []) do
    criticals =
      Enum.filter(vulnerability_attrs, fn v ->
        Map.get(v, :severity) == "critical" or Map.get(v, "severity") == "critical"
      end)

    if criticals != [] do
      first = hd(criticals)
      repo_name = Map.get(repo, :name) || Map.get(repo, :external_id) || repo.url
      cve_id = Map.get(first, :cve_id) || Map.get(first, "cve_id")
      pkg_name = Map.get(first, :package_name) || Map.get(first, "package_name")
      pkg_ver = Map.get(first, :package_version) || Map.get(first, "package_version")

      title =
        Map.get(first, :title) || Map.get(first, :summary) || Map.get(first, "title") ||
          Map.get(first, "summary")

      payload = %{
        event: "vulnerability_critical",
        repository_id: repo.id,
        repository_name: repo_name,
        repository_url: repo.url,
        project_id: repo.project_id,
        domain_id: repo.domain_id,
        critical_count: length(criticals),
        cve_id: cve_id,
        package_name: pkg_name,
        package_version: pkg_ver,
        title: title,
        dedup_key: "cve:#{repo.id}:#{cve_id}",
        ravner_url: build_repo_url(repo)
      }

      dispatch_security_event(:vulnerability_critical, payload, opts)
    else
      {:ok, []}
    end
  end

  @doc """
  Alerts on repository findings the policy cares about, beyond critical severity:

    * `vulnerability_known_exploited`: open finding listed in CISA KEV.
    * `vulnerability_blocked`: open finding the policy decided BLOCK.

  Accepted findings (`accepted_risk: true`) are skipped. One alert per event,
  for the first finding, with the count; deduplicated per CVE like critical alerts.
  """
  @spec dispatch_policy_alerts(map(), [map()], keyword()) :: {:ok, [Oban.Job.t()]}
  def dispatch_policy_alerts(repo, vulnerability_attrs, opts \\ []) do
    open = Enum.reject(vulnerability_attrs, &(Map.get(&1, :accepted_risk) == true))

    known_exploited = Enum.filter(open, &(Map.get(&1, :known_exploited) == true))
    blocked = Enum.filter(open, &(Map.get(&1, :policy_decision) == "BLOCK"))

    [
      {"vulnerability_known_exploited", "kev", known_exploited},
      {"vulnerability_blocked", "block", blocked}
    ]
    |> Enum.reject(fn {_event, _prefix, items} -> items == [] end)
    |> Enum.flat_map(fn {event, prefix, items} ->
      first = hd(items)
      cve_id = Map.get(first, :cve_id)

      payload = %{
        event: event,
        repository_id: repo.id,
        repository_name: Map.get(repo, :name) || Map.get(repo, :external_id) || repo.url,
        repository_url: repo.url,
        project_id: repo.project_id,
        domain_id: repo.domain_id,
        count: length(items),
        cve_id: cve_id,
        package_name: Map.get(first, :package_name),
        package_version: Map.get(first, :package_version),
        title: Map.get(first, :summary) || Map.get(first, :title),
        decision: Map.get(first, :policy_decision),
        dedup_key: "#{prefix}:#{repo.id}:#{cve_id}",
        ravner_url: build_repo_url(repo)
      }

      {:ok, jobs} = dispatch_security_event(String.to_atom(event), payload, opts)
      jobs
    end)
    |> then(&{:ok, &1})
  end

  @doc """
  Dispatches an alert when active leaked secrets or credentials are discovered in VCS.
  """
  @spec dispatch_secret_leaks(map(), [map()], keyword()) ::
          {:ok, [Oban.Job.t()]} | {:error, term()}
  def dispatch_secret_leaks(repo, active_findings, opts \\ []) do
    active =
      Enum.filter(active_findings, fn s ->
        Map.get(s, :status) == "active" or Map.get(s, "status") == "active"
      end)

    if active != [] do
      first = hd(active)
      repo_name = Map.get(repo, :name) || Map.get(repo, :external_id) || repo.url
      file_path = Map.get(first, :file_path) || Map.get(first, "file_path")
      line_number = Map.get(first, :line_number) || Map.get(first, "line_number")
      rule_name = Map.get(first, :rule_name) || Map.get(first, "rule_name")
      masked_value = Map.get(first, :masked_value) || Map.get(first, "masked_value")
      fingerprint = Map.get(first, :fingerprint_sha256) || Map.get(first, "fingerprint_sha256")

      payload = %{
        event: "secret_leak",
        repository_id: repo.id,
        repository_name: repo_name,
        repository_url: repo.url,
        project_id: repo.project_id,
        domain_id: repo.domain_id,
        leaks_count: length(active),
        file_path: file_path,
        line_number: line_number,
        rule_name: rule_name,
        masked_value: masked_value,
        dedup_key: "secret:#{repo.id}:#{fingerprint}",
        ravner_url: build_repo_url(repo)
      }

      dispatch_security_event(:secret_leak, payload, opts)
    else
      {:ok, []}
    end
  end

  @doc """
  Dispatches an alert when an SSL certificate is expiring in <= 14 days.
  """
  @spec dispatch_ssl_expiry(integer(), String.t(), map(), keyword()) ::
          {:ok, [Oban.Job.t()]} | {:error, term()}
  def dispatch_ssl_expiry(domain_id, domain_name, ssl_data, opts \\ []) do
    days = Map.get(ssl_data, :ssl_days_remaining) || Map.get(ssl_data, "ssl_days_remaining")

    if is_integer(days) and days <= 14 do
      payload = %{
        event: "ssl_expiry",
        domain_id: domain_id,
        domain_name: domain_name,
        days_remaining: days,
        issuer: Map.get(ssl_data, :ssl_issuer) || Map.get(ssl_data, "ssl_issuer"),
        valid_until: Map.get(ssl_data, :ssl_valid_until) || Map.get(ssl_data, "ssl_valid_until"),
        dedup_key: "ssl:#{domain_id}:#{days}",
        ravner_url: build_domain_url(domain_id)
      }

      dispatch_security_event(:ssl_expiry, payload, opts)
    else
      {:ok, []}
    end
  end

  @doc """
  Sends a synchronous test webhook message to verify configuration.
  """
  @spec send_test_webhook(NotificationRecipient.t() | integer(), keyword()) ::
          {:ok, Req.Response.t()} | {:error, term()}
  def send_test_webhook(recipient_or_id, opts \\ [])

  def send_test_webhook(recipient_id, opts) when is_integer(recipient_id) do
    case Repo.get(NotificationRecipient, recipient_id) do
      nil -> {:error, :recipient_not_found}
      recipient -> send_test_webhook(recipient, opts)
    end
  end

  def send_test_webhook(%NotificationRecipient{} = recipient, opts) do
    payload = %{
      event: "test",
      message: "Test webhook from Ravner enterprise security & uptime alerting.",
      sent_at: DateTime.utc_now(),
      recipient_id: recipient.id
    }

    WebhookDispatcher.deliver_event(recipient, "test", payload, opts)
  end

  @doc """
  Sends a synchronous test alert to one of the globally configured encrypted ChatOps
  channels (`:slack`, `:teams`, `:discord`, or `:telegram`).
  """
  @spec send_test_channel(atom() | String.t(), keyword()) ::
          {:ok, Req.Response.t()} | {:error, term()}
  def send_test_channel(channel, opts \\ []) do
    payload = %{
      event: "test",
      message: "Test notification from Ravner Delivery Settings.",
      sent_at: DateTime.utc_now(),
      ravner_url: build_base_url()
    }

    case to_string(channel) do
      ch when ch in ["slack", "teams", "discord"] ->
        dispatch_test_webhook_channel(ch, payload, opts)

      "telegram" ->
        dispatch_test_telegram_channel(payload, opts)

      _ ->
        {:error, :unknown_channel}
    end
  end

  defp dispatch_test_webhook_channel(channel, payload, opts) do
    case DeliverySettings.get("chatops_#{channel}_webhook_url") do
      url when is_binary(url) and url != "" ->
        WebhookDispatcher.dispatch(url, channel, "test", payload, opts)

      _ ->
        {:error, :not_configured}
    end
  end

  defp dispatch_test_telegram_channel(payload, opts) do
    token = DeliverySettings.get("chatops_telegram_bot_token")
    chat_id = DeliverySettings.get("chatops_telegram_chat_id")

    cond do
      is_nil(token) or token == "" -> {:error, :not_configured}
      is_nil(chat_id) or chat_id == "" -> {:error, :missing_chat_id}
      true -> TelegramDispatcher.dispatch(token, chat_id, "test", payload, opts)
    end
  end

  defp build_base_url do
    Ravner.endpoint_url()
  rescue
    _e in [ArgumentError, KeyError, UndefinedFunctionError] -> nil
  end

  # ── Recipient Resolution ───────────────────────────────────────────────────

  defp resolve_alert_recipients(domain_id) when is_integer(domain_id) do
    case Ravner.Uptime.Notifications.resolve_recipients(domain_id) do
      [] -> list_global_recipients()
      recipients -> recipients
    end
  end

  defp resolve_alert_recipients(_), do: list_global_recipients()

  defp list_global_recipients do
    case Repo.one(from p in NotificationPolicy, where: p.scope == "global" and p.enabled == true) do
      nil ->
        []

      %NotificationPolicy{} = policy ->
        NotificationRecipient
        |> where(policy_id: ^policy.id)
        |> Repo.all()
    end
  end

  # A policy webhook that is also a ChatOps channel of an enabled rule would post twice.
  defp chatops_urls_for(event, payload) do
    rule_event =
      case event do
        "vulnerability_critical" ->
          "critical_cve"

        "secret_leak" ->
          "secret_leak"

        "ssl_expiry" ->
          if Map.get(payload, :days_remaining, 14) < 7,
            do: "ssl_expiry_urgent",
            else: "ssl_expiry_warning"

        _ ->
          nil
      end

    case rule_event && Rules.get_rule_by_event_type(rule_event) do
      %{enabled: true, channels: channels} ->
        for channel <- channels, channel in ["slack", "teams", "discord"] do
          DeliverySettings.get("chatops_#{channel}_webhook_url")
        end

      _ ->
        []
    end
  end

  defp maybe_put_dedup_key(args, nil), do: args
  defp maybe_put_dedup_key(args, dedup_key), do: Map.put(args, "dedup_key", dedup_key)

  defp build_domain_url(nil), do: nil

  defp build_domain_url(domain_id) do
    base = Ravner.endpoint_url()
    "#{base}/domains/#{domain_id}"
  rescue
    _e in [ArgumentError, KeyError, UndefinedFunctionError] -> nil
  end

  defp build_repo_url(repo) do
    base = Ravner.endpoint_url()

    if repo.project_id do
      "#{base}/admin/projects/#{repo.project_id}"
    else
      "#{base}/admin/repositories"
    end
  rescue
    _e in [ArgumentError, KeyError, UndefinedFunctionError] -> nil
  end
end
