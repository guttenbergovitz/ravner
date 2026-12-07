defmodule RavnerWeb.AdminLive.BreachFindingsLive do
  @moduledoc """
  Admin UI LiveView for triaging dark-web breach findings inside `<Layouts.admin_shell>` (ADR 0020).
  """

  use RavnerWeb, :live_view
  alias Ravner.BreachFindingCtx

  @valid_statuses ~w(all new resolved false_positive ignored)
  @valid_severities ~w(all critical high medium low)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Breach Findings")
     |> assign(:status_filter, "all")
     |> assign(:severity_filter, "all")
     |> assign(:search_query, "")
     |> load_and_filter()}
  end

  @impl true
  def handle_event("set_status_filter", %{"status" => status}, socket)
      when status in @valid_statuses do
    {:noreply, socket |> assign(:status_filter, status) |> apply_filters()}
  end

  @impl true
  def handle_event("set_severity_filter", %{"severity" => sev}, socket)
      when sev in @valid_severities do
    {:noreply, socket |> assign(:severity_filter, sev) |> apply_filters()}
  end

  @impl true
  def handle_event("search", %{"query" => query}, socket) do
    {:noreply, socket |> assign(:search_query, query) |> apply_filters()}
  end

  @impl true
  def handle_event("set_status", %{"id" => id, "status" => status}, socket) do
    case BreachFindingCtx.set_status(String.to_integer(id), status) do
      {:ok, _} ->
        {:noreply,
         socket
         |> load_and_filter()
         |> put_flash(:info, "Status updated to #{status}.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to update status.")}
    end
  end

  defp load_and_filter(socket) do
    socket
    |> assign(:all_findings, BreachFindingCtx.list_findings())
    |> apply_filters()
  end

  defp apply_filters(socket) do
    all = socket.assigns[:all_findings] || []
    status = socket.assigns.status_filter
    sev = socket.assigns.severity_filter
    q = socket.assigns.search_query |> String.trim() |> String.downcase()

    filtered =
      Enum.filter(all, fn f ->
        (status == "all" or f.status == status) and
          (sev == "all" or f.severity == sev) and
          (q == "" or
             String.contains?(String.downcase(f.domain || ""), q) or
             String.contains?(String.downcase(f.title || ""), q) or
             String.contains?(String.downcase(f.source || ""), q))
      end)

    assign(socket, :findings, filtered)
  end
end
