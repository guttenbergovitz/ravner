defmodule RavnerWeb.AdminLive.Renewals do
  @moduledoc """
  Unified chronological Renewal Calendar combining Primary SSL/TLS certificates
  and operational WHOIS domain registrations (ADR 0020).
  """
  use RavnerWeb, :live_view

  alias Ravner.Domains

  @valid_horizons ~w(overdue 30d 60d 90d all)
  @valid_kinds ~w(all ssl whois risk_exception)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Renewal Calendar")
     |> assign(:horizon, "30d")
     |> assign(:kind_filter, "all")
     |> assign(:search_query, "")
     |> load_and_filter()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    horizon =
      if params["horizon"] in @valid_horizons, do: params["horizon"], else: socket.assigns.horizon

    kind =
      if params["kind"] in @valid_kinds, do: params["kind"], else: socket.assigns.kind_filter

    {:noreply,
     socket
     |> assign(:horizon, horizon)
     |> assign(:kind_filter, kind)
     |> apply_filters()}
  end

  @impl true
  def handle_event("set_horizon", %{"horizon" => h}, socket) when h in @valid_horizons do
    {:noreply, socket |> assign(:horizon, h) |> apply_filters()}
  end

  @impl true
  def handle_event("set_kind", %{"kind" => k}, socket) when k in @valid_kinds do
    {:noreply, socket |> assign(:kind_filter, k) |> apply_filters()}
  end

  @impl true
  def handle_event("search", %{"query" => q}, socket) do
    {:noreply, socket |> assign(:search_query, q) |> apply_filters()}
  end

  @impl true
  def handle_event("export_csv", _params, socket) do
    now = DateTime.utc_now()

    csv =
      ["Type,Asset,Provider/Issuer,Expires,Days Remaining,Lifecycle"]
      |> Enum.concat(Enum.map(socket.assigns.renewals, &format_csv_row/1))
      |> Enum.join("\n")

    {:noreply,
     push_event(socket, "download_csv", %{
       filename: "renewals-#{DateTime.to_iso8601(now) |> String.slice(0, 10)}.csv",
       content: csv <> "\n"
     })}
  end

  defp load_and_filter(socket) do
    all = Domains.list_renewals()

    overdue_count = Enum.count(all, &(&1.days_remaining < 0))
    due_14d_count = Enum.count(all, &(&1.days_remaining >= 0 and &1.days_remaining <= 14))
    due_30d_count = Enum.count(all, &(&1.days_remaining >= 0 and &1.days_remaining <= 30))

    socket
    |> assign(:all_renewals, all)
    |> assign(:overdue_count, overdue_count)
    |> assign(:due_14d_count, due_14d_count)
    |> assign(:due_30d_count, due_30d_count)
    |> apply_filters()
  end

  defp apply_filters(socket) do
    all = socket.assigns[:all_renewals] || []
    horizon = socket.assigns.horizon
    kind = socket.assigns.kind_filter
    q = socket.assigns.search_query |> String.trim() |> String.downcase()

    filtered =
      Enum.filter(all, fn item ->
        matches_horizon?(item, horizon) and matches_kind?(item, kind) and matches_query?(item, q)
      end)

    assign(socket, :renewals, filtered)
  end

  defp matches_horizon?(%{days_remaining: d}, "overdue"), do: d < 0
  defp matches_horizon?(%{days_remaining: d}, "30d"), do: d <= 30
  defp matches_horizon?(%{days_remaining: d}, "60d"), do: d <= 60
  defp matches_horizon?(%{days_remaining: d}, "90d"), do: d <= 90
  defp matches_horizon?(_, "all"), do: true

  defp matches_kind?(_, "all"), do: true
  defp matches_kind?(%{kind: :ssl}, "ssl"), do: true
  defp matches_kind?(%{kind: :whois}, "whois"), do: true
  defp matches_kind?(%{kind: :risk_exception}, "risk_exception"), do: true
  defp matches_kind?(_, _), do: false

  defp matches_query?(_, ""), do: true

  defp matches_query?(item, q) do
    String.contains?(String.downcase(item.title || ""), q) or
      String.contains?(String.downcase(item.subtitle || ""), q)
  end

  defp format_csv_row(item) do
    [
      to_string(item.kind),
      escape_csv(item.title),
      escape_csv(item.subtitle || ""),
      Calendar.strftime(item.expires_at, "%Y-%m-%d"),
      to_string(item.days_remaining),
      to_string(item.lifecycle_state)
    ]
    |> Enum.join(",")
  end

  defp escape_csv(str) do
    if String.contains?(str, [",", "\"", "\n"]) do
      "\"" <> String.replace(str, "\"", "\"\"") <> "\""
    else
      str
    end
  end

  defp kind_tone(:risk_exception), do: :warning
  defp kind_tone(_kind), do: :info

  defp urgency_tone(days) when days < 0, do: :danger
  defp urgency_tone(days) when days <= 14, do: :warning
  defp urgency_tone(_days), do: :success
end
