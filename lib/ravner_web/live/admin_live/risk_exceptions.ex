defmodule RavnerWeb.AdminLive.RiskExceptions do
  @moduledoc """
  Admin LiveView for formal, time-bounded Risk Acceptance governance (ADR 0021).
  """
  use RavnerWeb, :live_view

  alias Ravner.Governance.RiskExceptions
  alias Ravner.Inventory

  @valid_statuses ~w(active all expired revoked)

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope

    {:ok,
     socket
     |> assign(:page_title, "Risk Exceptions")
     |> assign(:status_filter, "active")
     |> assign(:search_query, "")
     |> assign(:creating?, false)
     |> assign(:people, Inventory.list_people(scope: scope))
     |> assign(:form, blank_form())
     |> load_and_filter()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    if Enum.any?(~w(target_type target_id finding_ref title), &Map.has_key?(params, &1)) do
      prefill = %{
        "target_type" => params["target_type"] || "application",
        "target_id" => params["target_id"] || "",
        "finding_ref" => params["finding_ref"] || "",
        "title" => params["title"] || ""
      }

      {:noreply,
       socket
       |> assign(:creating?, true)
       |> assign(:form, blank_form(prefill))}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_event("set_status", %{"status" => status}, socket) when status in @valid_statuses do
    {:noreply, socket |> assign(:status_filter, status) |> apply_filters()}
  end

  @impl true
  def handle_event("search", %{"query" => q}, socket) do
    {:noreply, socket |> assign(:search_query, q) |> apply_filters()}
  end

  @impl true
  def handle_event("toggle_create", _params, socket) do
    {:noreply,
     socket
     |> assign(:creating?, not socket.assigns.creating?)
     |> assign(:form, blank_form())}
  end

  @impl true
  def handle_event("create_exception", %{"exception" => params}, socket) do
    actor = socket.assigns.current_scope.user
    days = parse_days(params["duration_days"])

    expires_at =
      DateTime.add(DateTime.utc_now(), days * 86_400, :second) |> DateTime.truncate(:second)

    attrs = %{
      target_type: params["target_type"] || "application",
      target_id: parse_int(params["target_id"]) || 0,
      finding_ref: String.trim(params["finding_ref"] || ""),
      title: String.trim(params["title"] || ""),
      justification: String.trim(params["justification"] || ""),
      owner_person_id: parse_int(params["owner_person_id"]),
      expires_at: expires_at
    }

    case RiskExceptions.create_risk_exception(attrs, actor: actor) do
      {:ok, _created} ->
        {:noreply,
         socket
         |> assign(:creating?, false)
         |> assign(:form, blank_form())
         |> put_flash(:info, "Risk exception approved and audited.")
         |> load_and_filter()}

      {:error, _reason} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Could not create risk exception. Ensure all required fields are filled."
         )}
    end
  end

  @impl true
  def handle_event("revoke_exception", %{"id" => id}, socket) do
    actor = socket.assigns.current_scope.user
    ex = RiskExceptions.get_risk_exception!(id)

    case RiskExceptions.revoke_risk_exception(ex, "Revoked via Admin UI", actor: actor) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Risk exception revoked.")
         |> load_and_filter()}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not revoke risk exception.")}
    end
  end

  @impl true
  def handle_event("renew_exception", %{"id" => id}, socket) do
    actor = socket.assigns.current_scope.user
    ex = RiskExceptions.get_risk_exception!(id)

    new_expiry =
      DateTime.add(DateTime.utc_now(), 90 * 86_400, :second) |> DateTime.truncate(:second)

    case RiskExceptions.renew_risk_exception(ex, new_expiry, nil, actor: actor) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Risk exception renewed for 90 days.")
         |> load_and_filter()}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not renew risk exception.")}
    end
  end

  defp load_and_filter(socket) do
    RiskExceptions.expire_overdue_exceptions()
    all = RiskExceptions.list_risk_exceptions()

    socket
    |> assign(:all_exceptions, all)
    |> apply_filters()
  end

  defp apply_filters(socket) do
    all = socket.assigns[:all_exceptions] || []
    status = socket.assigns.status_filter
    q = socket.assigns.search_query |> String.trim() |> String.downcase()

    filtered =
      Enum.filter(all, fn ex ->
        (status == "all" or ex.status == status) and
          (q == "" or
             String.contains?(String.downcase(ex.title || ""), q) or
             String.contains?(String.downcase(ex.finding_ref || ""), q) or
             String.contains?(String.downcase(ex.justification || ""), q))
      end)

    assign(socket, :exceptions, filtered)
  end

  defp blank_form(overrides \\ %{}) do
    defaults = %{
      "target_type" => "application",
      "target_id" => "",
      "finding_ref" => "",
      "title" => "",
      "justification" => "",
      "duration_days" => "90",
      "owner_person_id" => ""
    }

    to_form(Map.merge(defaults, overrides), as: :exception)
  end

  defp parse_days(val) do
    case parse_int(val) do
      d when is_integer(d) and d >= 1 and d <= 365 -> d
      _ -> 90
    end
  end

  defp parse_int(nil), do: nil
  defp parse_int(""), do: nil

  defp parse_int(str) when is_binary(str) do
    case Integer.parse(String.trim(str)) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp exception_tone("active"), do: :warning
  defp exception_tone("expired"), do: :danger
  defp exception_tone(_), do: :neutral
end
