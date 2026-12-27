defmodule RavnerWeb.AdminLive.Connections do
  @moduledoc "All outside services with their state. The wizard connects and changes them."
  use RavnerWeb, :live_view

  alias Ravner.Integrations.Connections

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket |> assign(page_title: "Connections", testing: nil) |> load()}
  end

  defp load(socket) do
    groups =
      for {kind, label, services} <- Connections.groups() do
        rows =
          for s <- services do
            %{
              id: s.id,
              label: s.label,
              state: Connections.state(s),
              tested: Connections.tested(s)
            }
          end

        {kind, label, rows}
      end

    assign(socket, :groups, groups)
  end

  @impl true
  def handle_event("test", %{"id" => id}, %{assigns: %{testing: nil}} = socket) do
    case Connections.get(id) do
      %{kind: :repositories} = service ->
        {:noreply,
         socket
         |> assign(:testing, id)
         |> start_async(:test, fn -> Connections.test_saved(service) end)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("test", _params, socket), do: {:noreply, socket}

  def handle_event("disconnect", %{"id" => id}, socket) do
    case Connections.get(id) do
      %{kind: kind, label: label} = service when kind != :repositories ->
        :ok = Connections.disconnect(service)
        {:noreply, socket |> load() |> put_flash(:info, "#{label} is disconnected.")}

      _ ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_async(:test, result, socket) do
    {level, message} =
      case result do
        {:ok, {:ok, message}} -> {:info, message}
        {:ok, {:error, message}} -> {:error, message}
        {:exit, _reason} -> {:error, "The test stopped unexpectedly."}
      end

    {:noreply, socket |> assign(:testing, nil) |> load() |> put_flash(level, message)}
  end

  defp group_note(kind) when kind in [:email, :sms],
    do: "One service at a time. Connecting another one replaces it."

  defp group_note(:chat), do: "Routing rules decide which messages go to which chat."
  defp group_note(:tickets), do: "Create a ticket from a finding on the application page."
  defp group_note(:repositories), do: "Read access is enough: commits, dependencies and secrets."

  defp state_badge(%{state: :off}), do: {:neutral, "Not connected"}
  defp state_badge(%{state: :server, tested: nil}), do: {:info, "Set on the server"}
  defp state_badge(%{tested: nil}), do: {:warning, "Connected, not tested"}
  defp state_badge(%{tested: %{ok?: true, on: on}}), do: {:success, "Works, tested #{on}"}
  defp state_badge(%{tested: %{on: on}}), do: {:danger, "Test failed #{on}"}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.admin_shell
      flash={@flash}
      current_scope={@current_scope}
      current_path={assigns[:current_path]}
    >
      <div class="page-container py-10">
        <RavnerWeb.DS.page_header
          eyebrow="Settings"
          title="Connections"
          lead="Services Ravner sends messages through, creates tickets in or reads code from. Each one is set up step by step and tested before it is saved."
        />

        <div class="mt-8 flex flex-col gap-6">
          <RavnerWeb.DS.setting_section
            :for={{kind, label, rows} <- @groups}
            id={"connections-#{kind}"}
            title={label}
            description={group_note(kind)}
          >
            <ul class="divide-y divide-(--border)">
              <li
                :for={row <- rows}
                id={"connection-#{row.id}"}
                class="flex flex-wrap items-center justify-between gap-3 py-3"
              >
                <div class="flex flex-wrap items-center gap-3">
                  <span class="font-semibold text-(--text-strong)">{row.label}</span>
                  <% {tone, text} = state_badge(row) %>
                  <RavnerWeb.DS.status_badge tone={tone}>{text}</RavnerWeb.DS.status_badge>
                </div>
                <div class="flex flex-wrap gap-2">
                  <RavnerWeb.DS.button
                    :if={kind == :repositories and row.state != :off}
                    id={"connection-test-#{row.id}"}
                    size={:sm}
                    phx-click="test"
                    phx-value-id={row.id}
                    disabled={@testing != nil}
                  >
                    {if @testing == row.id, do: "Testing…", else: "Test"}
                  </RavnerWeb.DS.button>
                  <RavnerWeb.DS.button
                    :if={kind != :repositories and row.state == :connected}
                    id={"connection-disconnect-#{row.id}"}
                    size={:sm}
                    phx-click="disconnect"
                    phx-value-id={row.id}
                    data-confirm={"Disconnect #{row.label} and delete its saved credentials?"}
                  >
                    Disconnect
                  </RavnerWeb.DS.button>
                  <RavnerWeb.DS.link_button
                    id={"connection-open-#{row.id}"}
                    size={:sm}
                    navigate={~p"/admin/settings/connections/#{row.id}"}
                  >
                    {if row.state == :connected, do: "Change", else: "Connect"}
                  </RavnerWeb.DS.link_button>
                </div>
              </li>
            </ul>
          </RavnerWeb.DS.setting_section>
        </div>
      </div>
    </Layouts.admin_shell>
    """
  end
end
