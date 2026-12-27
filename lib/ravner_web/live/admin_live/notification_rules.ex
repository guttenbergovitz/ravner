defmodule RavnerWeb.AdminLive.NotificationRules do
  use RavnerWeb, :live_view

  alias Ravner.DeliverySettings
  alias Ravner.Notifications
  alias Ravner.Notifications.{Preview, Rule, Rules}

  @allowed_tabs %{
    "rules" => :rules,
    "logs" => :logs,
    "recipients" => :recipients
  }

  @impl true
  def mount(_params, _session, socket) do
    actor = socket.assigns.current_scope.user

    {:ok,
     socket
     |> assign(:page_title, "Notification Routing & Rules")
     |> assign(:active_tab, :rules)
     |> assign(:rules, Notifications.list_rules(actor: actor))
     |> assign(:allowed_channels, Rule.allowed_channels())
     |> assign(:chatops_status, DeliverySettings.chatops_status())
     |> assign(:weekly_digest_enabled, DeliverySettings.get("weekly_digest_enabled") == "true")
     |> assign(:log_channel_filter, "all")
     |> assign(:log_status_filter, "all")
     |> assign(:delivery_logs, Notifications.list_delivery_logs(limit: 50))
     |> assign(:gaps, nil)
     |> assign(:preview_domain_id, nil)
     |> assign(:preview, [])}
  end

  @impl true
  def handle_event("set_tab", %{"tab" => tab}, socket) do
    case Map.fetch(@allowed_tabs, tab) do
      {:ok, active_tab} ->
        socket =
          case active_tab do
            :logs -> reload_logs(socket)
            :recipients -> assign(socket, :gaps, Preview.gaps(socket.assigns.rules))
            :rules -> socket
          end

        {:noreply, assign(socket, :active_tab, active_tab)}

      :error ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("preview_domain", %{"domain_id" => value}, socket) do
    case Integer.parse(value) do
      {id, ""} ->
        {:noreply,
         socket
         |> assign(:preview_domain_id, id)
         |> assign(:preview, Preview.for_domain(id, socket.assigns.rules))}

      _ ->
        {:noreply, socket |> assign(:preview_domain_id, nil) |> assign(:preview, [])}
    end
  end

  @impl true
  def handle_event("save_rule", %{"event_type" => event_type} = params, socket) do
    actor = socket.assigns.current_scope.user

    case Notifications.get_rule_by_event_type(event_type, actor: actor) do
      nil ->
        {:noreply, put_flash(socket, :error, "Unknown notification rule.")}

      rule ->
        attrs = build_rule_attrs(params)

        case Notifications.update_rule(rule, attrs, actor: actor) do
          {:ok, _updated} ->
            {:noreply,
             socket
             |> assign(:rules, Notifications.list_rules(actor: actor))
             |> put_flash(:info, "Saved routing rule for #{rule.label}.")}

          {:error, reason} ->
            {:noreply, put_flash(socket, :error, "Could not save rule: #{inspect(reason)}")}
        end
    end
  end

  @impl true
  def handle_event("reset_defaults", _params, socket) do
    actor = socket.assigns.current_scope.user

    case Notifications.reset_rules_to_defaults(actor: actor) do
      {:ok, rules} ->
        {:noreply,
         socket
         |> assign(:rules, rules)
         |> put_flash(:info, "All notification rules restored to recommended defaults.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Reset failed: #{inspect(reason)}")}
    end
  end

  @impl true
  def handle_event("toggle_weekly_digest", _params, socket) do
    new_enabled = not socket.assigns.weekly_digest_enabled
    DeliverySettings.set("weekly_digest_enabled", if(new_enabled, do: "true", else: "false"))

    msg =
      if new_enabled,
        do: "Weekly Executive Digest enabled (Mondays 07:30 UTC).",
        else: "Weekly Executive Digest paused."

    {:noreply,
     socket
     |> assign(:weekly_digest_enabled, new_enabled)
     |> put_flash(:info, msg)}
  end

  @impl true
  def handle_event("filter_logs", params, socket) do
    channel = Map.get(params, "channel", "all")
    status = Map.get(params, "status", "all")

    {:noreply,
     socket
     |> assign(:log_channel_filter, channel)
     |> assign(:log_status_filter, status)
     |> reload_logs()}
  end

  defp reload_logs(socket) do
    logs =
      Notifications.list_delivery_logs(
        channel: socket.assigns.log_channel_filter,
        status: socket.assigns.log_status_filter,
        limit: 50
      )

    assign(socket, :delivery_logs, logs)
  end

  defp build_rule_attrs(params) do
    channels =
      params
      |> Map.get("channels", [])
      |> List.wrap()
      |> Enum.filter(&(&1 in Rule.allowed_channels()))

    %{
      enabled: truthy?(params["enabled"]),
      notify_functional_owners: truthy?(params["notify_functional_owners"]),
      notify_business_owners: truthy?(params["notify_business_owners"]),
      notify_security_admins: truthy?(params["notify_security_admins"]),
      channels: channels,
      cooldown_minutes: parse_non_neg_int(params["cooldown_minutes"], 60),
      business_escalation_minutes: parse_non_neg_int(params["business_escalation_minutes"], 0)
    }
  end

  defp truthy?(val), do: val in ["true", "on", true]

  defp parse_non_neg_int(val, default) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} when n >= 0 -> n
      _ -> default
    end
  end

  defp parse_non_neg_int(val, _default) when is_integer(val) and val >= 0, do: val
  defp parse_non_neg_int(_val, default), do: default

  defp rule_connected?(event_type), do: Rules.connected?(event_type)

  defp list_or([], empty), do: empty
  defp list_or(values, _empty), do: Enum.join(values, ", ")

  defp channel_list(channels),
    do: channels |> Enum.map(&channel_label(to_string(&1))) |> list_or("none configured")

  def channel_label("email"), do: "Email"
  def channel_label("slack"), do: "Slack"
  def channel_label("teams"), do: "Teams"
  def channel_label("discord"), do: "Discord"
  def channel_label("telegram"), do: "Telegram"
  def channel_label("sms"), do: "SMS"
  def channel_label(other), do: other
end
