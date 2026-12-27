defmodule RavnerWeb.OwnershipLive.Discovery do
  @moduledoc """
  Discovery progress (`/ownership/discovery`): how much is known about each domain and the
  open questions, grouped by the person or company to ask.
  """
  use RavnerWeb, :live_view

  alias Ravner.Inventory.DiscoveryProgress

  @impl true
  def mount(_params, _session, socket) do
    rows = DiscoveryProgress.rows(scope: socket.assigns.current_scope)

    {:ok,
     socket
     |> assign(:page_title, "Discovery")
     |> assign(:rows, rows)
     |> assign(:companies, companies(rows))}
  end

  @impl true
  def handle_params(params, _url, socket) do
    company = params["company"] || ""
    step = Enum.find(steps(), &(to_string(&1) == params["step"]))
    rows = Enum.filter(socket.assigns.rows, &(company == "" or company_id(&1) == company))
    shown = if step, do: Enum.filter(rows, &(&1.step == step)), else: rows

    {:noreply,
     socket
     |> assign(company: company, step: step, total: length(rows))
     |> assign(:counts, DiscoveryProgress.counts(rows))
     |> assign(:groups, DiscoveryProgress.by_contact(shown))
     |> assign(:known, if(step == :done, do: shown, else: []))}
  end

  @impl true
  def handle_event("company", %{"company" => company}, socket) do
    {:noreply, push_patch(socket, to: discovery_path(company, socket.assigns.step))}
  end

  defp steps, do: Keyword.keys(DiscoveryProgress.steps())

  defp discovery_path(company, step) do
    query = for {k, v} <- [company: company, step: step], v not in [nil, ""], do: {k, v}
    ~p"/ownership/discovery?#{query}"
  end

  defp companies(rows) do
    for(%{domain: %{organization: %{id: id} = org}} <- rows, uniq: true) do
      {org.display_name || org.name, to_string(id)}
    end
    |> Enum.sort()
    |> Kernel.++([{"No company", "none"}])
  end

  defp company_id(%{domain: %{organization: %{id: id}}}), do: to_string(id)
  defp company_id(_row), do: "none"

  defp percent(_count, 0), do: 0
  defp percent(count, total), do: round(100 * count / total)

  defp contact_path(%{kind: :person, id: id}), do: ~p"/ownership/people/#{id}"
  defp contact_path(%{kind: :company, id: id}), do: ~p"/ownership/organizations/#{id}"
  defp contact_path(_), do: nil

  defp contact_note(%{kind: :company}), do: "Company, no person named yet"
  defp contact_note(%{kind: :name}), do: "Not in the people directory"
  defp contact_note(%{kind: :nobody}), do: "These domains have no project, company or brand"
  defp contact_note(_), do: nil

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.section_shell
      flash={@flash}
      current_scope={@current_scope}
      current_path={assigns[:current_path]}
      label="Section navigation"
      sidebar_id="page-sidebar"
    >
      <:sidebar>
        <Layouts.page_sidebar current_path={assigns[:current_path]} current_scope={@current_scope} />
      </:sidebar>
      <div class="page-container py-10">
        <RavnerWeb.DS.page_header
          eyebrow="Ownership"
          title="Discovery"
          lead="What we know about each domain, what to ask next and whom to ask. Redirects, placeholders and archived domains are left out."
        >
          <:stats>
            <RavnerWeb.DS.stat label="Domains" value={@total} />
            <RavnerWeb.DS.stat label="Known" value={@counts.done} />
            <RavnerWeb.DS.stat label="Open questions" value={@total - @counts.done} />
          </:stats>
        </RavnerWeb.DS.page_header>

        <RavnerWeb.Components.OwnershipNav.ownership_tabs
          active={:discovery}
          current_scope={@current_scope}
        />

        <div class="grid grid-cols-1 items-start gap-10 lg:grid-cols-[280px_minmax(0,1fr)]">
          <div>
            <form id="discovery-company-filter" phx-change="company" class="mb-6">
              <RavnerWeb.DS.select
                id="discovery-company"
                name="company"
                label="Owning company"
                prompt="All companies"
                value={@company}
                options={@companies}
              />
            </form>

            <ul id="discovery-steps" class="flex flex-col gap-2">
              <li :for={{step, label} <- DiscoveryProgress.steps()}>
                <.link
                  id={"discovery-step-#{step}"}
                  patch={discovery_path(@company, if(@step == step, do: nil, else: step))}
                  aria-current={@step == step && "true"}
                  class={[
                    "block rounded-md border px-3 py-2 text-sm no-underline transition-colors",
                    @step == step && "border-(--accent) bg-(--accent-soft)",
                    @step != step && "border-transparent hover:bg-(--surface-muted)"
                  ]}
                >
                  <span class="flex justify-between gap-3 text-(--text)">
                    <span>{label}</span>
                    <span class="tabular-nums text-(--text-strong)">{@counts[step]}</span>
                  </span>
                  <RavnerWeb.DS.bar
                    value={percent(@counts[step], @total)}
                    tone={if step == :done, do: :success, else: :info}
                    label={label}
                    class="mt-1.5"
                  />
                </.link>
              </li>
            </ul>
          </div>

          <div class="min-w-0">
            <RavnerWeb.DS.empty_block :if={@groups == [] and @known == []}>
              <p class="text-sm text-(--muted)">No open questions here.</p>
            </RavnerWeb.DS.empty_block>

            <section :for={{ask, rows} <- @groups} class="mb-8" data-ask={ask.label}>
              <h2 class="font-display text-xl text-(--text-strong)">
                <%= if ask.kind == :nobody do %>
                  {ask.label}
                <% else %>
                  Ask
                  <%= if path = contact_path(ask) do %>
                    <RavnerWeb.DS.text_link navigate={path}>{ask.label}</RavnerWeb.DS.text_link>
                  <% else %>
                    {ask.label}
                  <% end %>
                <% end %>
                <span class="text-sm text-(--muted)">({length(rows)})</span>
              </h2>
              <p :if={note = contact_note(ask)} class="mt-1 text-xs text-(--muted)">{note}</p>
              <.domain_rows rows={rows} />
            </section>

            <section :if={@known != []}>
              <h2 class="font-display text-xl text-(--text-strong)">Known</h2>
              <.domain_rows rows={@known} />
            </section>
          </div>
        </div>
      </div>
    </Layouts.section_shell>
    """
  end

  attr :rows, :list, required: true

  defp domain_rows(assigns) do
    ~H"""
    <RavnerWeb.DS.card class="mt-3 divide-y divide-(--border) overflow-hidden p-0">
      <RavnerWeb.DS.list_row
        :for={row <- @rows}
        navigate={~p"/domains/#{row.domain.id}"}
        title={row.domain.name}
      >
        <:meta>{row.question || row.application.name}</:meta>
      </RavnerWeb.DS.list_row>
    </RavnerWeb.DS.card>
    """
  end
end
