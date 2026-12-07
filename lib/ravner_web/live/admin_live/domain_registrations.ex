defmodule RavnerWeb.AdminLive.DomainRegistrations do
  @moduledoc """
  LiveView for administrative WHOIS/RDAP domain registration triage and lifecycle management (ADR 0020).
  """
  use RavnerWeb, :live_view

  alias Ravner.Domains
  alias Ravner.Domains.Domain

  @operational_states Domain.operational_states()
  @all_states Domain.operational_states() ++ [:deprecated, :decommissioned, :abandoned]

  @lifecycle_options [
    {"Priority", "priority"},
    {"Active", "active"},
    {"Under Review", "under_review"},
    {"Placeholder", "placeholder"},
    {"Redirect (Internal)", "redirect_internal"},
    {"Redirect (External)", "redirect_external"},
    {"Deprecated", "deprecated"},
    {"Decommissioned", "decommissioned"},
    {"Abandoned", "abandoned"}
  ]

  @lifecycle_map %{
    "priority" => :priority,
    "active" => :active,
    "under_review" => :under_review,
    "placeholder" => :placeholder,
    "redirect_internal" => :redirect_internal,
    "redirect_external" => :redirect_external,
    "deprecated" => :deprecated,
    "decommissioned" => :decommissioned,
    "abandoned" => :abandoned
  }

  @valid_statuses ~w(all expired expiring_30d expiring_90d healthy)

  @impl true
  def mount(_params, _session, socket) do
    if admin?(socket.assigns.current_scope) do
      {:ok,
       socket
       |> assign(:page_title, "Domain Registrations")
       |> assign(:lifecycle_options, @lifecycle_options)
       |> assign(:status_filter, "all")
       |> assign(:search_query, "")
       |> assign(:include_retired?, false)
       |> fetch_and_filter()}
    else
      {:ok,
       socket
       |> put_flash(:error, "Admin access required")
       |> push_navigate(to: ~p"/dashboard")}
    end
  end

  @impl true
  def handle_params(params, _url, socket) do
    status =
      if params["status"] in @valid_statuses,
        do: params["status"],
        else: socket.assigns.status_filter

    {:noreply, socket |> assign(:status_filter, status) |> apply_filters()}
  end

  @impl true
  def handle_event("set_status", %{"status" => status}, socket) when status in @valid_statuses do
    {:noreply, socket |> assign(:status_filter, status) |> apply_filters()}
  end

  @impl true
  def handle_event("search", %{"query" => query}, socket) do
    {:noreply, socket |> assign(:search_query, query) |> apply_filters()}
  end

  @impl true
  def handle_event("toggle_retired", _params, socket) do
    {:noreply,
     socket
     |> assign(:include_retired?, not socket.assigns.include_retired?)
     |> fetch_and_filter()}
  end

  @impl true
  def handle_event("deprecate_domain", %{"id" => id}, socket) do
    update_domain_lifecycle(socket, id, :deprecated)
  end

  @impl true
  def handle_event(
        "change_lifecycle",
        %{"domain_id" => id, "lifecycle_state" => state_str},
        socket
      ) do
    case Map.get(@lifecycle_map, state_str) do
      nil -> {:noreply, put_flash(socket, :error, "Invalid lifecycle state.")}
      new_state -> update_domain_lifecycle(socket, id, new_state)
    end
  end

  @impl true
  def handle_event("export_csv", _params, socket) do
    domains = socket.assigns.domains
    now = DateTime.utc_now()

    csv =
      ["Domain,Lifecycle,Status,Days Remaining,Expires,Registrar,Registered"]
      |> Enum.concat(Enum.map(domains, &format_csv_row/1))
      |> Enum.join("\n")

    socket =
      push_event(socket, "download_csv", %{
        filename: "domain-registrations-#{DateTime.to_iso8601(now) |> String.slice(0, 10)}.csv",
        content: csv <> "\n"
      })

    {:noreply, socket}
  end

  @impl true
  def handle_event("bulk_scan", %{"limit" => limit}, socket) do
    limit = String.to_integer(limit)

    ids =
      socket.assigns.domains
      |> Enum.take(limit)
      |> Enum.map(& &1.id)

    Ravner.Scans.enqueue_domain_scans(ids, "rdap")

    {:noreply, put_flash(socket, :info, "Queued RDAP scan for #{length(ids)} domain(s).")}
  end

  defp update_domain_lifecycle(socket, id, new_state) do
    actor = socket.assigns.current_scope.user
    domain = Domains.get_domain!(id)

    case Domains.update_domain(domain, %{lifecycle_state: new_state}, actor: actor) do
      {:ok, updated} ->
        {:noreply,
         socket
         |> put_flash(:info, "Marked #{updated.name} as #{new_state}.")
         |> fetch_and_filter()}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not update domain lifecycle.")}
    end
  end

  defp fetch_and_filter(socket) do
    now = DateTime.utc_now()
    states = if socket.assigns.include_retired?, do: @all_states, else: @operational_states

    all_domains =
      Domains.list_domain_registrations(states)
      |> Enum.map(fn d ->
        days_remaining =
          if d.expiration_date, do: DateTime.diff(d.expiration_date, now, :day), else: nil

        Map.put(d, :days_remaining, days_remaining)
      end)

    socket
    |> assign(:all_domains, all_domains)
    |> apply_filters()
  end

  defp apply_filters(socket) do
    all_domains = socket.assigns[:all_domains] || []
    status = socket.assigns.status_filter
    query = socket.assigns.search_query |> String.trim() |> String.downcase()

    filtered =
      Enum.filter(all_domains, fn dom ->
        matches_status?(dom, status) and matches_query?(dom, query)
      end)

    assign(socket, :domains, filtered)
  end

  defp matches_status?(_dom, "all"), do: true
  defp matches_status?(%{days_remaining: nil}, _), do: false
  defp matches_status?(%{days_remaining: d}, "expired"), do: d < 0
  defp matches_status?(%{days_remaining: d}, "expiring_30d"), do: d >= 0 and d <= 30
  defp matches_status?(%{days_remaining: d}, "expiring_90d"), do: d >= 0 and d <= 90
  defp matches_status?(%{days_remaining: d}, "healthy"), do: d > 90
  defp matches_status?(_, _), do: true

  defp matches_query?(_dom, ""), do: true

  defp matches_query?(dom, q) do
    String.contains?(String.downcase(dom.name || ""), q) or
      String.contains?(String.downcase(dom.registrar || ""), q)
  end

  defp format_csv_row(d) do
    expired = d.days_remaining != nil and d.days_remaining < 0
    status = if expired, do: "Expired", else: "#{d.days_remaining} days"

    expires =
      if d.expiration_date, do: Calendar.strftime(d.expiration_date, "%Y-%m-%d"), else: ""

    registered =
      if d.registration_date, do: Calendar.strftime(d.registration_date, "%Y-%m-%d"), else: ""

    [
      escape_csv_field(d.name),
      to_string(d.lifecycle_state),
      status,
      to_string(d.days_remaining || ""),
      expires,
      escape_csv_field(d.registrar || ""),
      registered
    ]
    |> Enum.join(",")
  end

  defp escape_csv_field(nil), do: ""

  defp escape_csv_field(field) do
    field = to_string(field)

    if String.contains?(field, [",", "\"", "\n"]) do
      "\"" <> String.replace(field, "\"", "\"\"") <> "\""
    else
      field
    end
  end

  defp admin?(%{user: %{role: :admin}}), do: true
  defp admin?(_), do: false
end
