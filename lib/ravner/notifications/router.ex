defmodule Ravner.Notifications.Router do
  @moduledoc """
  Unified notification router evaluating `Ravner.Notifications.Rule`,
  cooldown windows (`notification_delivery_logs`), and dynamic ownership audiences
  (`AudienceResolver`) before enqueueing Oban dispatch jobs.
  """

  require Logger

  alias Ravner.Notifications.{AudienceResolver, DeliveryLogs, Rules}
  alias Ravner.Workers.NotificationDispatchWorker

  @type route_result :: %{
          status: :dispatched | :disabled | :cooldown_skipped | :no_recipients | :unknown_rule,
          jobs: [Oban.Job.t()],
          escalation_scheduled?: boolean()
        }

  @doc """
  Routes an event through its configured `NotificationRule`, applies cooldown suppression,
  resolves functional/business owners and active ChatOps channels, and enqueues
  asynchronous delivery jobs on the `:notifications` Oban queue.

  `include_business_owners: true` adds them at once whatever the rule says, for the end of
  a problem they were told about.
  """
  @spec route_event(atom() | String.t(), map(), map(), keyword()) :: {:ok, route_result()}
  def route_event(event_type, context, payload, opts \\ [])
      when is_map(context) and is_map(payload) do
    event_str = to_string(event_type)
    stage = Keyword.get(opts, :stage, :initial)
    dedup_key = Map.get(payload, :dedup_key) || Map.get(payload, "dedup_key")

    case Rules.get_rule_by_event_type(event_str) do
      nil ->
        {:ok, %{status: :unknown_rule, jobs: [], escalation_scheduled?: false}}

      %{enabled: false} ->
        {:ok, %{status: :disabled, jobs: [], escalation_scheduled?: false}}

      rule ->
        rule =
          if opts[:include_business_owners],
            do: %{rule | notify_business_owners: true, business_escalation_minutes: 0},
            else: rule

        if stage == :initial and
             DeliveryLogs.in_cooldown?(event_str, dedup_key, rule.cooldown_minutes) do
          {:ok, %{status: :cooldown_skipped, jobs: [], escalation_scheduled?: false}}
        else
          dispatch_for_rule(rule, event_str, context, payload, stage, dedup_key)
        end
    end
  end

  defp dispatch_for_rule(rule, event_str, context, payload, stage, dedup_key) do
    audience = AudienceResolver.resolve(context, rule, stage: stage)
    stage_str = to_string(stage)
    domain_id = extract_int(context, :domain_id) || extract_int(payload, :domain_id)
    project_id = extract_int(context, :project_id) || extract_int(payload, :project_id)

    enriched_payload =
      payload
      |> stringify_keys()
      |> maybe_put_non_empty("teams_handles", audience.teams_handles)
      |> maybe_put_non_empty("slack_handles", audience.slack_handles)
      |> maybe_put_non_empty("telegram_handles", audience.telegram_handles)
      |> maybe_put_non_empty("owner_labels", audience.owner_labels)

    base_meta = %{
      "event_type" => event_str,
      "stage" => stage_str,
      "dedup_key" => dedup_key,
      "domain_id" => domain_id,
      "project_id" => project_id,
      "payload" => enriched_payload
    }

    jobs =
      []
      |> maybe_enqueue_email(audience.email_recipients, base_meta)
      |> maybe_enqueue_chatops(audience.chatops_channels, base_meta)
      |> maybe_enqueue_sms(audience.sms_numbers, base_meta)

    {jobs, escalation_scheduled?} =
      if audience.business_escalation_pending? do
        case enqueue_escalation(rule, base_meta, context) do
          {:ok, job} -> {[job | jobs], true}
          _ -> {jobs, false}
        end
      else
        {jobs, false}
      end

    status = if jobs == [], do: :no_recipients, else: :dispatched

    {:ok,
     %{status: status, jobs: Enum.reverse(jobs), escalation_scheduled?: escalation_scheduled?}}
  end

  defp maybe_enqueue_email(jobs, [], _base_meta), do: jobs

  defp maybe_enqueue_email(jobs, recipients, base_meta) do
    args =
      base_meta
      |> Map.put("channel", "email")
      |> Map.put("recipients", recipients)

    enqueue_and_prepend(jobs, args, [])
  end

  defp maybe_enqueue_chatops(jobs, [], _base_meta), do: jobs

  defp maybe_enqueue_chatops(jobs, channels, base_meta) do
    Enum.reduce(channels, jobs, fn ch, acc ->
      args = Map.put(base_meta, "channel", to_string(ch))
      enqueue_and_prepend(acc, args, [])
    end)
  end

  defp maybe_enqueue_sms(jobs, [], _base_meta), do: jobs

  defp maybe_enqueue_sms(jobs, numbers, base_meta) do
    args =
      base_meta
      |> Map.put("channel", "sms")
      |> Map.put("recipients", numbers)

    enqueue_and_prepend(jobs, args, [])
  end

  defp enqueue_escalation(rule, base_meta, context) do
    downtime_window_id = extract_int(context, :downtime_window_id)

    args =
      base_meta
      |> Map.put("action", "escalate")
      |> Map.put("stage", "escalation")
      |> Map.put("downtime_window_id", downtime_window_id)

    args
    |> NotificationDispatchWorker.new(schedule_in: rule.business_escalation_minutes * 60)
    |> Oban.insert()
  end

  defp enqueue_and_prepend(jobs, args, opts) do
    case args |> NotificationDispatchWorker.new(opts) |> Oban.insert() do
      {:ok, job} ->
        [job | jobs]

      {:error, reason} ->
        Logger.warning("Failed to enqueue notification dispatch job: #{inspect(reason)}")
        jobs
    end
  end

  defp extract_int(map, key) when is_map(map) do
    case Map.get(map, key) || Map.get(map, Atom.to_string(key)) do
      val when is_integer(val) -> val
      %{id: id} when is_integer(id) -> id
      _ -> nil
    end
  end

  defp maybe_put_non_empty(map, _key, []), do: map
  defp maybe_put_non_empty(map, key, values) when is_list(values), do: Map.put(map, key, values)

  defp stringify_keys(map) when is_map(map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), normalize_json_val(v)}
      {k, v} -> {to_string(k), normalize_json_val(v)}
    end)
  end

  defp normalize_json_val(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  defp normalize_json_val(%NaiveDateTime{} = dt), do: NaiveDateTime.to_iso8601(dt)
  defp normalize_json_val(%Date{} = d), do: Date.to_iso8601(d)
  defp normalize_json_val(v) when is_map(v) and not is_struct(v), do: stringify_keys(v)
  defp normalize_json_val(v) when is_list(v), do: Enum.map(v, &normalize_json_val/1)
  defp normalize_json_val(v), do: v
end
