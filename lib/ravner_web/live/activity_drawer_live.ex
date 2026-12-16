defmodule RavnerWeb.ActivityDrawerLive do
  @moduledoc """
  Footer status bar and activity log for the signed-in user.

  Collapsed, it is a one-line bar: current status, the latest event and a
  log toggle. Expanded, a log panel opens below it and the page gets matching
  bottom padding (see `html.activity-open` in app.css), so it never covers
  content. Toggle with the log button or the backtick key; Escape closes it.
  """
  use RavnerWeb, :live_view

  alias Ravner.ActivityLog
  alias Ravner.Domains
  alias RavnerWeb.DomainLive.Index, as: DomainIndex

  @max_entries 30
  @idle_timeout 30_000

  @impl true
  def mount(_params, %{"user_id" => user_id} = session, socket) do
    scope = Map.get(session, "scope")

    idle_ref =
      if connected?(socket) do
        ActivityLog.subscribe(user_id)
        Process.send_after(self(), :idle_tick, @idle_timeout)
      end

    {:ok,
     socket
     |> assign(:scope, scope)
     |> assign(:quick_counts, if(connected?(socket), do: load_counts(scope), else: %{}))
     |> assign(:entries, [])
     |> assign(:mode, :idle)
     |> assign(:expanded, false)
     |> assign(:idle_ref, idle_ref)}
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:scope, nil)
     |> assign(:quick_counts, %{})
     |> assign(:entries, [])
     |> assign(:mode, :idle)
     |> assign(:expanded, false)
     |> assign(:idle_ref, nil)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div
      id="activity-drawer"
      phx-hook=".ActivityDrawer"
      data-expanded={to_string(@expanded)}
      class="dark fixed bottom-0 inset-x-0 z-40 border-t border-(--border) bg-(--surface-muted) text-(--muted) font-mono text-xs"
    >
      <div class="flex items-center gap-3 h-9 px-4">
        <span class={[
          "size-1.5 rounded-full shrink-0",
          @mode == :active && "bg-(--success)",
          @mode == :idle && "bg-(--border-strong)"
        ]} />
        <span class="truncate min-w-0 text-(--text)">{status_text(@mode, @entries)}</span>
        <nav
          aria-label="Attention"
          class="hidden lg:flex items-center gap-3 min-w-0 flex-1 overflow-hidden"
        >
          <%= for view <- Domains.quick_views() do %>
            <.link
              navigate={~p"/domains?quick=#{view}"}
              class="truncate hover:text-(--text-strong) transition-colors"
            >
              {DomainIndex.quick_view_label(view)}
              <span class={[
                "tabular-nums",
                Map.get(@quick_counts, view, 0) > 0 && "text-(--warning)"
              ]}>
                {Map.get(@quick_counts, view, 0)}
              </span>
            </.link>
          <% end %>
        </nav>
        <span class="hidden md:inline shrink-0 text-(--muted)">
          Press <kbd class="px-1 border border-(--border) rounded">`</kbd> for log
        </span>
        <button
          id="activity-toggle"
          type="button"
          phx-click="toggle_drawer"
          aria-expanded={to_string(@expanded)}
          aria-controls="activity-panel"
          class="btn-line btn-xs shrink-0"
        >
          Log ({length(@entries)})
        </button>
      </div>

      <div
        id="activity-panel"
        class={["border-t border-(--border) overflow-y-auto h-56", !@expanded && "hidden"]}
      >
        <%= if @entries == [] do %>
          <p class="px-4 py-3">No activity this session.</p>
        <% else %>
          <ol id="activity-log" class="px-4 py-2 space-y-0.5">
            <%= for {ts, level, msg} <- Enum.reverse(@entries) do %>
              <li class="flex items-start gap-3">
                <span class="shrink-0 text-(--muted)">{ts}</span>
                <span class={[
                  level == :step && "text-(--text)",
                  level == :done && "text-(--success)",
                  level == :error && "text-(--danger)"
                ]}>
                  {msg}
                </span>
              </li>
            <% end %>
          </ol>
        <% end %>
      </div>
    </div>

    <script :type={Phoenix.LiveView.ColocatedHook} name=".ActivityDrawer">
      export default {
        mounted() {
          const html = document.documentElement
          this.sync = () => {
            const open = this.el.dataset.expanded === "true"
            html.classList.toggle("activity-open", open)
            localStorage.setItem("activity_drawer_expanded", open)
            if (open) {
              const panel = document.getElementById("activity-panel")
              if (panel) panel.scrollTop = panel.scrollHeight
            }
          }
          this.onKey = (e) => {
            if (e.key === "Escape" && this.el.dataset.expanded === "true") {
              this.pushEvent("set_expanded", {expanded: false})
              return
            }
            if (e.key !== "`" || e.metaKey || e.ctrlKey || e.altKey) return
            if (e.target.closest && e.target.closest("input, textarea, select, [contenteditable]")) return
            e.preventDefault()
            this.pushEvent("toggle_drawer", {})
          }
          window.addEventListener("keydown", this.onKey)
          if (localStorage.getItem("activity_drawer_expanded") === "true") {
            this.pushEvent("set_expanded", {expanded: true})
          }
          this.sync()
        },
        updated() {
          this.sync()
        },
        destroyed() {
          window.removeEventListener("keydown", this.onKey)
          document.documentElement.classList.remove("activity-open")
        }
      }
    </script>
    """
  end

  @impl true
  def handle_event("toggle_drawer", _, socket) do
    {:noreply, assign(socket, :expanded, !socket.assigns.expanded)}
  end

  @impl true
  def handle_event("set_expanded", %{"expanded" => expanded}, socket) do
    {:noreply, assign(socket, :expanded, expanded)}
  end

  @impl true
  def handle_info({:activity, level, message, timestamp}, socket) do
    entries = Enum.take([{timestamp, level, message} | socket.assigns.entries], @max_entries)

    if socket.assigns.idle_ref, do: Process.cancel_timer(socket.assigns.idle_ref)
    idle_ref = Process.send_after(self(), :idle_tick, @idle_timeout)

    {:noreply,
     socket
     |> assign(:entries, entries)
     |> assign(:mode, :active)
     |> assign(:idle_ref, idle_ref)
     |> maybe_refresh_counts(level)}
  end

  @impl true
  def handle_info(:idle_tick, socket) do
    {:noreply, assign(socket, :mode, :idle)}
  end

  defp maybe_refresh_counts(socket, level) when level in [:done, :error],
    do: assign(socket, :quick_counts, load_counts(socket.assigns.scope))

  defp maybe_refresh_counts(socket, _level), do: socket

  defp load_counts(nil), do: %{}
  defp load_counts(scope), do: Domains.quick_view_counts(scope: scope)

  defp status_text(:active, [{_ts, _level, msg} | _]), do: msg
  defp status_text(:active, []), do: "Working…"
  defp status_text(:idle, [{_ts, _level, msg} | _]), do: "Last: " <> msg
  defp status_text(:idle, []), do: "Ready"
end
