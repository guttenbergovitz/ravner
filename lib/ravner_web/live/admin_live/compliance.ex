defmodule RavnerWeb.AdminLive.Compliance do
  @moduledoc """
  Evidence-based Compliance Readiness Matrix for ISO 27001:2022, NIS2, and DORA (ADR 0023).
  """
  use RavnerWeb, :live_view

  alias Ravner.Governance.{ComplianceEvaluator, ComplianceScope}

  @valid_frameworks ~w(all iso27001 nis2 dora)
  @valid_statuses ~w(all fail partial pass not_assessed)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Compliance Readiness")
     |> assign(:framework, "all")
     |> assign(:status_filter, "all")
     |> assign(:expanded_controls, MapSet.new())
     |> assign(:can_edit_scope, admin?(socket.assigns.current_scope))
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
  def handle_event("save_scope", %{"scope" => attrs}, socket) do
    fw = attrs["framework"]

    cond do
      not admin?(socket.assigns.current_scope) ->
        {:noreply, put_flash(socket, :error, "Only administrators can change regulatory scope.")}

      ComplianceScope.put(
        fw,
        parse_applicable(attrs["applicable"]),
        attrs["basis"],
        attrs["note"]
      ) ==
          :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "Scope saved for #{fw}.")
         |> evaluate_and_assign()}

      true ->
        {:noreply, put_flash(socket, :error, "Unknown framework.")}
    end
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
    |> assign(:scope, eval.scope)
    |> filter_controls()
  end

  defp scope_status("iso27001", scope), do: scope_status(scope["iso27001"])
  defp scope_status("nis2", scope), do: scope_status(scope["nis2"])
  defp scope_status("dora", scope), do: scope_status(scope["dora"])

  defp scope_status(%{applicable: true}), do: "in scope"
  defp scope_status(%{applicable: false}), do: "not in scope"
  defp scope_status(_), do: "not yet assessed"

  defp scope_meta(scope) do
    Enum.map_join(["iso27001", "nis2", "dora"], " · ", fn fw ->
      "#{framework_name(fw)}: #{scope_status(fw, scope)}"
    end)
  end

  defp out_of_scope?(scope, fw) when fw in ["iso27001", "nis2", "dora"],
    do: scope_status(fw, scope) == "not in scope"

  defp out_of_scope?(_scope, _fw), do: false

  defp framework_name("iso27001"), do: "ISO 27001:2022"
  defp framework_name("nis2"), do: "NIS2"
  defp framework_name("dora"), do: "DORA"
  defp framework_name(_), do: "All"

  defp status_tone(:pass), do: :success
  defp status_tone(:partial), do: :warning
  defp status_tone(:not_assessed), do: :neutral
  defp status_tone(_), do: :danger

  defp admin?(%{user: %{role: :admin}}), do: true
  defp admin?(_), do: false

  defp parse_applicable("true"), do: true
  defp parse_applicable("false"), do: false
  defp parse_applicable(_), do: nil

  defp filter_controls(socket) do
    controls = socket.assigns.evaluation.controls
    st = socket.assigns.status_filter

    filtered =
      case st do
        "fail" -> Enum.filter(controls, &(&1.status == :fail))
        "partial" -> Enum.filter(controls, &(&1.status == :partial))
        "pass" -> Enum.filter(controls, &(&1.status == :pass))
        "not_assessed" -> Enum.filter(controls, &(&1.status == :not_assessed))
        _ -> controls
      end

    assign(socket, :controls, filtered)
  end
end
