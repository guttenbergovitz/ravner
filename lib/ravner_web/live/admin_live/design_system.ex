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
    "library" => :library,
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
    },
    %{
      id: "dom-4",
      name: "api.ravner.io",
      lifecycle: :priority,
      tone: :success,
      status: "200 OK",
      findings: 1
    },
    %{
      id: "dom-5",
      name: "docs.ravner.io",
      lifecycle: :deprecated,
      tone: :neutral,
      status: "200 OK",
      findings: 0
    }
  ]

  @demo_filter_defaults %{query: "", lifecycle: "all", tone: "all"}

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Synergy Design System")
     |> assign(:active_tab, :tokens)
     |> assign(:demo_subtab, :overview)
     |> assign(:show_demo_modal, false)
     |> assign(:sample_rows, @sample_rows)
     |> assign(:demo_filter, @demo_filter_defaults)
     |> assign(:demo_findings_only, false)
     |> apply_demo_filter()}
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
  def handle_event("filter_demo_rows", params, socket) do
    filter = %{
      query: String.trim(params["query"] || ""),
      lifecycle: params["lifecycle"] || "all",
      tone: params["tone"] || "all"
    }

    {:noreply, socket |> assign(:demo_filter, filter) |> apply_demo_filter()}
  end

  @impl true
  def handle_event("reset_demo_filter", _params, socket) do
    {:noreply, socket |> assign(:demo_filter, @demo_filter_defaults) |> apply_demo_filter()}
  end

  @impl true
  def handle_event("toggle_demo_findings_only", _params, socket) do
    {:noreply, socket |> update(:demo_findings_only, &not/1) |> apply_demo_filter()}
  end

  @impl true
  def handle_event("open_demo_modal", _params, socket) do
    {:noreply, assign(socket, :show_demo_modal, true)}
  end

  @impl true
  def handle_event("close_demo_modal", _params, socket) do
    {:noreply, assign(socket, :show_demo_modal, false)}
  end

  defp apply_demo_filter(socket) do
    %{demo_filter: filter, demo_findings_only: findings_only?} = socket.assigns

    rows =
      @sample_rows
      |> Enum.filter(&matches_demo_filter?(&1, filter))
      |> Enum.reject(&(findings_only? and &1.findings == 0))

    assign(socket, :demo_filtered_rows, rows)
  end

  defp matches_demo_filter?(row, filter) do
    query = filter.query |> String.downcase()
    searchable = String.downcase("#{row.name} #{row.status}")

    (query == "" or String.contains?(searchable, query)) and
      (filter.lifecycle == "all" or to_string(row.lifecycle) == filter.lifecycle) and
      (filter.tone == "all" or to_string(row.tone) == filter.tone)
  end
end
