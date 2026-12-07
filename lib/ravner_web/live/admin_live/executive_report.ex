defmodule RavnerWeb.AdminLive.ExecutiveReport do
  @moduledoc """
  Printable & exportable Executive Readiness Report LiveView (ADR 0021).
  """
  use RavnerWeb, :live_view

  alias Ravner.Governance.ExecutiveReport
  alias Ravner.Workers.WeeklyExecutiveDigestWorker

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Executive Readiness Report")
     |> assign(:report, ExecutiveReport.build())}
  end

  @impl true
  def handle_event("export_markdown", _params, socket) do
    report = socket.assigns.report
    date = Calendar.strftime(report.generated_at, "%Y-%m-%d")

    {:noreply,
     push_event(socket, "download_csv", %{
       filename: "ravner-executive-report-#{date}.md",
       content: ExecutiveReport.to_markdown(report)
     })}
  end

  @impl true
  def handle_event("send_digest_now", _params, socket) do
    if socket.assigns.current_scope.user.role == :admin do
      case WeeklyExecutiveDigestWorker.deliver_now() do
        :ok ->
          {:noreply, put_flash(socket, :info, "Executive digest sent to active administrators.")}

        {:error, _reason} ->
          {:noreply,
           put_flash(
             socket,
             :error,
             "Failed to deliver executive digest. Check Delivery Settings."
           )}
      end
    else
      {:noreply, put_flash(socket, :error, "Admin access required.")}
    end
  end
end
