defmodule RavnerWeb.OwnershipLive.Discovery do
  @moduledoc """
  Discovery progress (`/ownership/discovery`): how much is known about each domain and the
  open questions, grouped by the person or company to ask.
  """
  use RavnerWeb, :live_view

  alias Ravner.Inventory
  alias Ravner.Inventory.{ClueCollection, DiscoveryClues, DiscoveryProgress}

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket |> assign(:page_title, "Discovery") |> load()}
  end

  defp load(socket) do
    scope = socket.assigns.current_scope
    rows = DiscoveryProgress.rows(scope: scope)

    socket
    |> assign(:rows, rows)
    |> assign(:companies, companies(rows))
    |> assign(:related, DiscoveryClues.related(scope: scope))
    |> assign(:waiting, Inventory.list_discovery_notes_waiting_for(scope.user))
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, apply_filters(socket, params)}
  end

  defp apply_filters(socket, params) do
    company = params["company"] || ""
    step = Enum.find(steps(), &(to_string(&1) == params["step"]))
    rows = Enum.filter(socket.assigns.rows, &(company == "" or company_id(&1) == company))
    shown = if step, do: Enum.filter(rows, &(&1.step == step)), else: rows

    socket
    |> assign(company: company, step: step, total: length(rows))
    |> assign(:counts, DiscoveryProgress.counts(rows))
    |> assign(:clues, ClueCollection.status(shown, socket.assigns.current_scope))
    |> assign(:shown, shown)
    |> assign(:groups, DiscoveryProgress.by_contact(shown))
    |> assign(:known, if(step == :done, do: shown, else: []))
  end

  @impl true
  def handle_event("company", %{"company" => company}, socket) do
    {:noreply, push_patch(socket, to: discovery_path(company, socket.assigns.step))}
  end

  # Covers the domains on screen, so a chosen company or step limits it.
  def handle_event("collect_clues", _params, socket) do
    %{shown: shown, current_scope: scope} = socket.assigns
    count = ClueCollection.start(shown, scope)

    {:noreply,
     socket
     |> assign(:clues, ClueCollection.status(shown, scope))
     |> put_flash(:info, "Checks queued for #{domains(count)}.")}
  end

  # Only notes waiting for this user can be answered here, whatever id the client sends.
  def handle_event("answer", %{"id" => id, "answer" => answer}, socket) do
    note = Enum.find(socket.assigns.waiting, &(to_string(&1.id) == id))
    opts = [actor: socket.assigns.current_scope.user]

    result =
      case {note, answer} do
        {nil, _} -> :error
        {note, "yes"} -> Inventory.confirm_discovery_note(note, opts)
        {note, "no"} -> Inventory.deny_discovery_note(note, opts)
        _ -> :error
      end

    params = %{"company" => socket.assigns.company, "step" => to_string(socket.assigns.step)}
    socket = socket |> load() |> apply_filters(params)

    case result do
      {:ok, _} -> {:noreply, put_flash(socket, :info, "Thank you, your answer is saved.")}
      _ -> {:noreply, put_flash(socket, :error, "Your answer could not be saved.")}
    end
  end

  defp domains(1), do: "1 domain"
  defp domains(count), do: "#{count} domains"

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

  # Weak clues are shown on the domain page only.
  defp hint(matches) do
    names = for %{strong?: true, name: name} <- matches || [], do: name
    if names != [], do: names |> Enum.take(3) |> Enum.join(", ")
  end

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

        <RavnerWeb.DS.panel
          :if={@waiting != []}
          id="discovery-waiting"
          title="Waiting for your answer"
          class="mb-10"
        >
          <ul class="flex flex-col divide-y divide-(--border)">
            <li
              :for={note <- @waiting}
              class="flex flex-wrap items-center justify-between gap-3 py-3"
            >
              <div class="min-w-0">
                <p class="text-sm font-semibold text-(--text-strong)">{note.domain.name}</p>
                <p class="text-sm text-(--text)">{note.body}</p>
              </div>
              <div class="flex gap-2">
                <RavnerWeb.DS.button
                  id={"discovery-yes-#{note.id}"}
                  size={:sm}
                  phx-click="answer"
                  phx-value-id={note.id}
                  phx-value-answer="yes"
                >
                  That is right
                </RavnerWeb.DS.button>
                <RavnerWeb.DS.button
                  id={"discovery-no-#{note.id}"}
                  size={:sm}
                  phx-click="answer"
                  phx-value-id={note.id}
                  phx-value-answer="no"
                >
                  Not true
                </RavnerWeb.DS.button>
              </div>
            </li>
          </ul>
        </RavnerWeb.DS.panel>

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
            <div
              :if={@clues.due != [] or @clues.checking > 0}
              id="discovery-collect"
              class="mb-8 flex flex-wrap items-center justify-between gap-3"
            >
              <p class="text-sm text-(--muted)">
                <span :if={@clues.due != []}>
                  {domains(length(@clues.due))} without an application and without a recent check.
                </span>
                <span :if={@clues.checking > 0}>
                  Checks are waiting or running for {domains(@clues.checking)}. Reload the page later for new clues.
                </span>
              </p>
              <RavnerWeb.DS.button
                :if={@clues.due != []}
                id="discovery-collect-button"
                size={:sm}
                phx-click="collect_clues"
                data-confirm={
                  "Ravner will connect to #{domains(length(@clues.due))}, also to sites run by contractors: DNS records, one visit to the site and its certificate. No vulnerability scan. Start?"
                }
              >
                Collect clues
              </RavnerWeb.DS.button>
            </div>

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
              <.domain_rows rows={rows} related={@related} />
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
  attr :related, :map, default: %{}

  defp domain_rows(assigns) do
    ~H"""
    <RavnerWeb.DS.card class="mt-3 divide-y divide-(--border) overflow-hidden p-0">
      <RavnerWeb.DS.list_row
        :for={row <- @rows}
        navigate={~p"/domains/#{row.domain.id}"}
        title={row.domain.name}
      >
        <:meta>
          <span>{row.question || row.application.name}</span>
          <span :if={hint = is_nil(row.application) && hint(@related[row.domain.id])}>
            Possibly the same as {hint}.
          </span>
        </:meta>
      </RavnerWeb.DS.list_row>
    </RavnerWeb.DS.card>
    """
  end
end
