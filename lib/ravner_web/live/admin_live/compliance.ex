defmodule RavnerWeb.AdminLive.Compliance do
  @moduledoc """
  Evidence-based Compliance Readiness Matrix for ISO 27001:2022, NIS2, and DORA (ADR 0023).
  """
  use RavnerWeb, :live_view

  alias Ravner.Governance.ComplianceEvaluator

  @valid_frameworks ~w(all iso27001 nis2 dora)
  @valid_statuses ~w(all fail partial pass)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Compliance Readiness")
     |> assign(:framework, "all")
     |> assign(:status_filter, "all")
     |> assign(:expanded_controls, MapSet.new())
     |> evaluate_and_assign()}
  end

  @impl true
  def handle_event("set_framework", %{"framework" => fw}, socket) when fw in @valid_frameworks do
    {:noreply, socket |> assign(:framework, fw) |> evaluate_and_assign()}
  end

  @impl true
  def handle_event("set_status", %{"status" => st}, socket) when st in @valid_statuses do
    {:noreply, socket |> assign(:status_filter, st) |> filter_controls()}
  end

  @impl true
  def handle_event("toggle_control_details", %{"id" => id}, socket) do
    expanded = socket.assigns.expanded_controls

    next =
      if MapSet.member?(expanded, id),
        do: MapSet.delete(expanded, id),
        else: MapSet.put(expanded, id)

    {:noreply, assign(socket, :expanded_controls, next)}
  end

  @impl true
  def handle_event("export_audit_pack", _params, socket) do
    eval = socket.assigns.evaluation
    date = Calendar.strftime(eval.evaluated_at, "%Y-%m-%d")

    {:noreply,
     push_event(socket, "download_csv", %{
       filename: "ravner-compliance-#{eval.framework}-#{date}.md",
       content: ComplianceEvaluator.to_markdown(eval)
     })}
  end

  defp evaluate_and_assign(socket) do
    eval = ComplianceEvaluator.evaluate(socket.assigns.framework)

    socket
    |> assign(:evaluation, eval)
    |> filter_controls()
  end

  defp filter_controls(socket) do
    controls = socket.assigns.evaluation.controls
    st = socket.assigns.status_filter

    filtered =
      case st do
        "fail" -> Enum.filter(controls, &(&1.status == :fail))
        "partial" -> Enum.filter(controls, &(&1.status == :partial))
        "pass" -> Enum.filter(controls, &(&1.status == :pass))
        _ -> controls
      end

    assign(socket, :controls, filtered)
  end
end
