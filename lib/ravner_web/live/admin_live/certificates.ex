defmodule RavnerWeb.AdminLive.Certificates do
  @moduledoc """
  LiveView for administrative SSL/TLS certificate triage and lifecycle management (ADR 0019).

  Defaults to Primary operational domains (`Apex`, `www.*`, and `:priority` subdomains)
  so noisy technical subdomains (`mx.*`, `mail.*`) and retired domains (`:deprecated`,
  `:abandoned`) do not drown out actionable expirations.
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

  @valid_scopes ~w(primary subdomains all)
  @valid_statuses ~w(all attention expired expiring_14d expiring_30d healthy)

  @impl true
  def mount(_params, _session, socket) do
    if admin?(socket.assigns.current_scope) do
      {:ok,
       socket
       |> assign(:page_title, "SSL Certificates")
       |> assign(:lifecycle_options, @lifecycle_options)
       |> assign(:scope_filter, "primary")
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
    scope =
      if params["scope"] in @valid_scopes, do: params["scope"], else: socket.assigns.scope_filter

    status =
      if params["status"] in @valid_statuses,
        do: params["status"],
        else: socket.assigns.status_filter

    {:noreply,
     socket
     |> assign(:scope_filter, scope)
     |> assign(:status_filter, status)
     |> apply_filters()}
  end

  @impl true
  def handle_event("set_scope", %{"scope" => scope}, socket) when scope in @valid_scopes do
    {:noreply,
     socket
     |> assign(:scope_filter, scope)
     |> apply_filters()}
  end

  @impl true
  def handle_event("set_status", %{"status" => status}, socket) when status in @valid_statuses do
    {:noreply,
     socket
     |> assign(:status_filter, status)
     |> apply_filters()}
  end

  @impl true
  def handle_event("search", %{"query" => query}, socket) do
    {:noreply,
     socket
     |> assign(:search_query, query)
     |> apply_filters()}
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
      nil ->
        {:noreply, put_flash(socket, :error, "Invalid lifecycle state.")}

      new_state ->
        update_domain_lifecycle(socket, id, new_state)
    end
  end

  @impl true
  def handle_event("export_csv", _params, socket) do
    certs = socket.assigns.certificates
    now = DateTime.utc_now()

    csv =
      ["Domain,Lifecycle,Scope,Status,Days Remaining,Expires,Issuer,Valid From"]
      |> Enum.concat(Enum.map(certs, &format_csv_row/1))
      |> Enum.join("\n")

    socket =
      push_event(socket, "download_csv", %{
        filename: "certificates-#{DateTime.to_iso8601(now) |> String.slice(0, 10)}.csv",
        content: csv <> "\n"
      })

    {:noreply, socket}
  end

  @impl true
  def handle_event("scan_expired", _params, socket) do
    ids =
      socket.assigns.certificates
      |> Enum.filter(fn c -> c.days_remaining != nil and c.days_remaining < 0 end)
      |> Enum.map(& &1.id)

    enqueue_ssl_scan(socket, ids, "expired")
  end

  @impl true
  def handle_event("scan_expiring_30d", _params, socket) do
    ids =
      socket.assigns.certificates
      |> Enum.filter(fn c ->
        c.days_remaining != nil and c.days_remaining >= 0 and c.days_remaining <= 30
      end)
      |> Enum.map(& &1.id)

    enqueue_ssl_scan(socket, ids, "expiring within 30 days")
  end

  @impl true
  def handle_event("bulk_scan", %{"limit" => limit}, socket) do
    limit = String.to_integer(limit)

    ids =
      socket.assigns.certificates
      |> Enum.take(limit)
      |> Enum.map(& &1.id)

    enqueue_ssl_scan(socket, ids, "matching")
  end

  # ── Helpers ─────────────────────────────────────────────────────────────────

  defp update_domain_lifecycle(socket, id, new_state) do
    actor = socket.assigns.current_scope.user
    domain = Domains.get_domain!(id)

    case Domains.update_domain(domain, %{lifecycle_state: new_state}, actor: actor) do
      {:ok, updated} ->
        suffix =
          if new_state in [:deprecated, :decommissioned, :abandoned],
            do: " (excluded from default SSL monitoring)",
            else: ""

        {:noreply,
         socket
         |> put_flash(:info, "Marked #{updated.name} as #{new_state}#{suffix}.")
         |> fetch_and_filter()}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not update domain lifecycle.")}
    end
  end

  defp enqueue_ssl_scan(socket, [], label) do
    {:noreply, put_flash(socket, :info, "No #{label} certificates in the current view to scan.")}
  end

  defp enqueue_ssl_scan(socket, ids, label) do
    Ravner.Scans.enqueue_domain_scans(ids, "ssl", queue: :ssl_checks)

    {:noreply, put_flash(socket, :info, "Queued SSL scan for #{length(ids)} #{label} domain(s).")}
  end

  defp fetch_and_filter(socket) do
    now = DateTime.utc_now()
    states = if socket.assigns.include_retired?, do: @all_states, else: @operational_states

    all_certs =
      Domains.list_ssl_certificates(states)
      |> Enum.map(fn cert ->
        days =
          if cert.valid_until do
            DateTime.diff(cert.valid_until, now, :day)
          else
            cert.days_remaining
          end

        cert
        |> Map.put(:days_remaining, days)
        |> Map.put(:primary?, primary_domain?(cert))
      end)

    socket
    |> assign(:all_certificates, all_certs)
    |> apply_filters()
  end

  defp apply_filters(socket) do
    all_certs = socket.assigns[:all_certificates] || []
    scope = socket.assigns.scope_filter
    status = socket.assigns.status_filter
    query = socket.assigns.search_query |> String.trim() |> String.downcase()

    primary_count = Enum.count(all_certs, & &1.primary?)
    subdomains_count = length(all_certs) - primary_count

    scoped_certs =
      case scope do
        "primary" -> Enum.filter(all_certs, & &1.primary?)
        "subdomains" -> Enum.reject(all_certs, & &1.primary?)
        _ -> all_certs
      end

    filtered =
      Enum.filter(scoped_certs, fn cert ->
        matches_status?(cert, status) and matches_query?(cert, query)
      end)

    expired_count =
      Enum.count(filtered, fn c -> c.days_remaining != nil and c.days_remaining < 0 end)

    expiring_30d_count =
      Enum.count(filtered, fn c ->
        c.days_remaining != nil and c.days_remaining >= 0 and c.days_remaining <= 30
      end)

    socket
    |> assign(:certificates, filtered)
    |> assign(:primary_count, primary_count)
    |> assign(:subdomains_count, subdomains_count)
    |> assign(:all_count, length(all_certs))
    |> assign(:expired_count, expired_count)
    |> assign(:expiring_30d_count, expiring_30d_count)
  end

  defp primary_domain?(cert) do
    is_nil(cert.parent_domain_id) or
      String.starts_with?(String.downcase(cert.name || ""), "www.") or
      cert.lifecycle_state == :priority
  end

  defp matches_status?(_cert, "all"), do: true
  defp matches_status?(%{days_remaining: nil}, _status), do: false
  defp matches_status?(%{days_remaining: d}, "attention"), do: d <= 14
  defp matches_status?(%{days_remaining: d}, "expired"), do: d < 0
  defp matches_status?(%{days_remaining: d}, "expiring_14d"), do: d >= 0 and d <= 14
  defp matches_status?(%{days_remaining: d}, "expiring_30d"), do: d >= 0 and d <= 30
  defp matches_status?(%{days_remaining: d}, "healthy"), do: d > 30
  defp matches_status?(_cert, _status), do: true

  defp matches_query?(_cert, ""), do: true

  defp matches_query?(cert, q) do
    String.contains?(String.downcase(cert.name || ""), q) or
      String.contains?(String.downcase(cert.issuer || ""), q)
  end

  defp format_csv_row(cert) do
    expired = cert.days_remaining != nil and cert.days_remaining < 0
    status = if expired, do: "Expired", else: "#{cert.days_remaining} days"
    scope = if cert.primary?, do: "Primary", else: "Subdomain"
    expires = if cert.valid_until, do: Calendar.strftime(cert.valid_until, "%Y-%m-%d"), else: ""
    valid_from = if cert.valid_from, do: Calendar.strftime(cert.valid_from, "%Y-%m-%d"), else: ""

    [
      escape_csv_field(cert.name),
      to_string(cert.lifecycle_state),
      scope,
      status,
      to_string(cert.days_remaining || ""),
      expires,
      escape_csv_field(cert.issuer || ""),
      valid_from
    ]
    |> Enum.join(",")
  end

  defp admin?(%{user: %{role: :admin}}), do: true
  defp admin?(_), do: false

  defp escape_csv_field(str) do
    str = to_string(str)

    if String.contains?(str, [",", "\"", "\n"]) do
      "\"" <> String.replace(str, "\"", "\"\"") <> "\""
    else
      str
    end
  end

  defp cert_tone(true, _expiring_soon), do: :danger
  defp cert_tone(false, true), do: :warning
  defp cert_tone(false, false), do: :success
end
