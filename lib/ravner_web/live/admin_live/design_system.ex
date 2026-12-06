defmodule RavnerWeb.AdminLive.DesignSystem do
  @moduledoc """
  Live in-app Storybook-style showcase for the Ravner **Synergy** Atomic Design System.

  Mounted at `/admin/design-system` behind `:require_admin` so operators and
  developers can inspect real server-rendered HEEx Tokens, Atoms, Molecules, and
  Organisms in both light and dark modes with zero external JS build tooling.
  """

  use RavnerWeb, :live_view

  @allowed_tabs %{
    "tokens" => :tokens,
    "atoms" => :atoms,
    "molecules" => :molecules,
    "organisms" => :organisms
  }

  @demo_subtabs %{
    "overview" => :overview,
    "security" => :security,
    "audit" => :audit
  }

  @sample_rows [
    %{
      id: "dom-1",
      name: "app.ravner.io",
      lifecycle: :priority,
      tone: :success,
      status: "200 OK",
      findings: 0
    },
    %{
      id: "dom-2",
      name: "legacy.ravner.io",
      lifecycle: :deprecated,
      tone: :warning,
      status: "301 Redirect",
      findings: 2
    },
    %{
      id: "dom-3",
      name: "staging-api.ravner.io",
      lifecycle: :under_review,
      tone: :danger,
      status: "TLS Expiring",
      findings: 5
    }
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Synergy Design System")
     |> assign(:active_tab, :tokens)
     |> assign(:demo_subtab, :overview)
     |> assign(:show_demo_modal, false)
     |> assign(:sample_rows, @sample_rows)}
  end

  @impl true
  def handle_event("set_tab", %{"tab" => tab}, socket) do
    case Map.fetch(@allowed_tabs, tab) do
      {:ok, active_tab} -> {:noreply, assign(socket, :active_tab, active_tab)}
      :error -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event("set_demo_subtab", %{"tab" => tab}, socket) do
    case Map.fetch(@demo_subtabs, tab) do
      {:ok, subtab} -> {:noreply, assign(socket, :demo_subtab, subtab)}
      :error -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event("open_demo_modal", _params, socket) do
    {:noreply, assign(socket, :show_demo_modal, true)}
  end

  @impl true
  def handle_event("close_demo_modal", _params, socket) do
    {:noreply, assign(socket, :show_demo_modal, false)}
  end
end
