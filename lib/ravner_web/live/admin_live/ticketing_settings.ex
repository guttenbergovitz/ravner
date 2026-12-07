defmodule RavnerWeb.AdminLive.TicketingSettings do
  @moduledoc """
  Admin LiveView for configuring encrypted Jira and GitHub Issues integrations (ADR 0022).
  """
  use RavnerWeb, :live_view

  alias Ravner.DeliverySettings

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Issue Trackers (Jira / GitHub)")
     |> assign(:trackers, DeliverySettings.issue_tracker_status())}
  end

  @impl true
  def handle_event("save_jira", %{"jira" => params}, socket) do
    {:ok, :saved} = DeliverySettings.save_jira_settings(params)

    {:noreply,
     socket
     |> assign(:trackers, DeliverySettings.issue_tracker_status())
     |> put_flash(:info, "Jira settings saved.")}
  end

  @impl true
  def handle_event("clear_jira", _params, socket) do
    {:ok, :cleared} = DeliverySettings.clear_jira_settings()

    {:noreply,
     socket
     |> assign(:trackers, DeliverySettings.issue_tracker_status())
     |> put_flash(:info, "Jira credentials cleared.")}
  end

  @impl true
  def handle_event("save_github", %{"github" => params}, socket) do
    {:ok, :saved} = DeliverySettings.save_github_issues_settings(params)

    {:noreply,
     socket
     |> assign(:trackers, DeliverySettings.issue_tracker_status())
     |> put_flash(:info, "GitHub Issues settings saved.")}
  end

  @impl true
  def handle_event("clear_github", _params, socket) do
    {:ok, :cleared} = DeliverySettings.clear_github_issues_settings()

    {:noreply,
     socket
     |> assign(:trackers, DeliverySettings.issue_tracker_status())
     |> put_flash(:info, "GitHub Issues credentials cleared.")}
  end
end
