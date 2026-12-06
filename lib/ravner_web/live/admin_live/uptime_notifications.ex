defmodule RavnerWeb.AdminLive.UptimeNotifications do
  use RavnerWeb, :live_view

  alias Ravner.Uptime.NotificationsAdmin

  @allowed_tabs %{
    "policies" => :policies,
    "groups" => :groups,
    "webhooks" => :webhooks,
    "sms" => :sms
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Uptime Notifications")
     |> assign(:active_tab, :policies)
     |> load_data()}
  end

  @impl true
  def handle_event("set_tab", %{"tab" => tab}, socket) do
    case Map.fetch(@allowed_tabs, tab) do
      {:ok, active_tab} -> {:noreply, assign(socket, :active_tab, active_tab)}
      :error -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event("create_global_policy", _params, socket) do
    case NotificationsAdmin.create_global_policy() do
      {:ok, _} -> {:noreply, load_data(socket) |> put_flash(:info, "Global policy created.")}
      {:error, _} -> {:noreply, put_flash(socket, :error, "Failed.")}
    end
  end

  @impl true
  def handle_event("create_group", %{"name" => name}, socket) do
    case NotificationsAdmin.create_group(name) do
      {:ok, _} -> {:noreply, load_data(socket) |> put_flash(:info, "Group created.")}
      {:error, _} -> {:noreply, put_flash(socket, :error, "Failed — name may already exist.")}
    end
  end

  @impl true
  def handle_event("add_recipient", params, socket) do
    attrs = %{
      policy_id: parse_id(params["policy_id"]),
      group_id: parse_id(params["group_id"]),
      user_id: parse_id(params["user_id"]),
      email: blank_to_nil(params["email"]),
      phone: blank_to_nil(params["phone"]),
      channels: params["channels"] || "email",
      webhook_url: blank_to_nil(params["webhook_url"]),
      webhook_type: params["webhook_type"] || "generic",
      secret_header: blank_to_nil(params["secret_header"])
    }

    case NotificationsAdmin.add_recipient(attrs) do
      {:ok, _} ->
        {:noreply, load_data(socket) |> put_flash(:info, "Recipient added.")}

      {:error, cs} ->
        {:noreply, put_flash(socket, :error, "Failed to add recipient: #{format_errors(cs)}")}
    end
  end

  @impl true
  def handle_event("test_webhook", %{"id" => id}, socket) do
    case Ravner.Notifications.send_test_webhook(String.to_integer(id)) do
      {:ok, _resp} ->
        {:noreply,
         put_flash(socket, :info, "Test webhook payload delivered successfully (HTTP 200).")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Test webhook failed: #{inspect(reason)}")}
    end
  end

  @impl true
  def handle_event("delete_recipient", %{"id" => id}, socket) do
    NotificationsAdmin.delete_recipient!(id)
    {:noreply, load_data(socket) |> put_flash(:info, "Removed.")}
  end

  @impl true
  def handle_event("delete_group", %{"id" => id}, socket) do
    NotificationsAdmin.delete_group!(id)
    {:noreply, load_data(socket) |> put_flash(:info, "Group removed.")}
  end

  defp load_data(socket) do
    %{
      policies: policies,
      groups: groups,
      users: users,
      webhook_recipients: webhook_recipients
    } = NotificationsAdmin.load_admin_data()

    sms_adapter =
      Application.get_env(:ravner, :uptime_sms_adapter)
      |> Module.split()
      |> List.last()

    socket
    |> assign(:policies, policies)
    |> assign(:groups, groups)
    |> assign(:users, users)
    |> assign(:sms_adapter, sms_adapter)
    |> assign(:webhook_recipients, webhook_recipients)
  end

  defp parse_id(nil), do: nil
  defp parse_id(""), do: nil
  defp parse_id(s) when is_binary(s), do: String.to_integer(s)
  defp parse_id(i), do: i

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(s), do: s

  defp format_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
    |> Enum.map_join("; ", fn {field, msgs} -> "#{field}: #{Enum.join(msgs, ", ")}" end)
  end
end
