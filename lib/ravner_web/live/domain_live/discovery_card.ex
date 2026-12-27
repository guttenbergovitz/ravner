defmodule RavnerWeb.DomainLive.DiscoveryCard do
  @moduledoc """
  "What runs here?" on the domain page: the applications of the domain, what people said
  about it, and one form that stores a new answer (`Ravner.Inventory.Discovery`).
  """
  use RavnerWeb, :live_component

  import RavnerWeb.DiscoveryComponents

  alias Ravner.{Domains, Inventory}
  alias Ravner.Inventory.{DiscoveryClues, DiscoveryLinks}
  alias RavnerWeb.ApplicationOptions

  @blank %{
    "application_name" => "",
    "app_type" => "unknown",
    "maintainer" => "",
    "body" => "",
    "source" => "",
    "certainty" => "assumed"
  }

  @impl true
  def mount(socket) do
    {:ok,
     assign(socket,
       open?: false,
       people: [],
       companies: [],
       params: @blank,
       error: nil,
       link: nil
     )}
  end

  @impl true
  def update(assigns, socket) do
    scope = assigns.current_scope

    {:ok,
     socket
     |> assign(assigns)
     |> assign(:can_record?, scope != nil and (scope.admin? or scope.editor?))
     |> assign(:notes, Inventory.list_discovery_notes_for_domain(assigns.domain.id))
     |> assign_related()}
  end

  @impl true
  def handle_event("open", _params, socket) do
    {:noreply,
     assign(socket,
       open?: true,
       people: Inventory.list_people(),
       companies: Inventory.list_organizations(),
       params: @blank,
       error: nil
     )}
  end

  def handle_event("close", _params, socket), do: {:noreply, assign(socket, :open?, false)}

  def handle_event("change", %{"discovery" => params}, socket) do
    {:noreply, assign(socket, params: Map.merge(@blank, params), error: nil)}
  end

  def handle_event("save", %{"discovery" => params}, socket) do
    domain = socket.assigns.domain

    with :ok <- authorize(socket),
         {:ok, _note} <- Inventory.record_discovery(domain, params, actor: actor(socket)) do
      send(self(), {:domain_updated, Domains.get_domain_with_preloads!(domain.id)})
      {:noreply, socket |> assign(:open?, false) |> reload()}
    else
      {:error, reason} ->
        {:noreply, assign(socket, params: Map.merge(@blank, params), error: message(reason))}
    end
  end

  def handle_event("confirm", %{"id" => id}, socket) do
    change_note(socket, id, &Inventory.confirm_discovery_note(&1, actor: actor(socket)))
  end

  def handle_event("deny", %{"id" => id}, socket) do
    change_note(socket, id, &Inventory.deny_discovery_note(&1, actor: actor(socket)))
  end

  def handle_event("create_link", %{"id" => id}, socket) do
    note = Enum.find(socket.assigns.notes, &(to_string(&1.id) == id))

    with false <- is_nil(note),
         {:ok, token} <- DiscoveryLinks.create(note, actor: actor(socket)) do
      {:noreply, socket |> assign(:link, {note.body, url(~p"/answer/#{token}")}) |> reload()}
    else
      _ ->
        send(self(), {:put_flash, :error, "The link could not be created."})
        {:noreply, reload(socket)}
    end
  end

  def handle_event("revoke_link", %{"id" => id}, socket) do
    socket
    |> assign(:link, nil)
    |> change_note(id, &DiscoveryLinks.revoke(&1, actor: actor(socket)))
  end

  def handle_event("delete", %{"id" => id}, socket) do
    change_note(socket, id, &Inventory.delete_discovery_note(&1, actor: actor(socket)))
  end

  def handle_event("accept_clue", %{"id" => id}, socket) do
    domain = socket.assigns.domain

    with :ok <- authorize(socket),
         {id, ""} <- Integer.parse(id),
         {:ok, _} <- Inventory.accept_discovery_clue(domain, id, actor: actor(socket)) do
      send(self(), {:domain_updated, Domains.get_domain_with_preloads!(domain.id)})
    else
      _ -> send(self(), {:put_flash, :error, "The application could not be linked."})
    end

    {:noreply, reload(socket)}
  end

  # Related domains help while no application is named; they are looked up once.
  defp assign_related(%{assigns: %{applications: [_ | _]}} = socket),
    do: assign(socket, :related, [])

  defp assign_related(%{assigns: %{related: _}} = socket), do: socket

  defp assign_related(socket) do
    %{domain: domain, current_scope: scope} = socket.assigns
    matches = [scope: scope] |> DiscoveryClues.related() |> Map.get(domain.id, [])
    apps = Inventory.list_applications(domain_ids: Enum.map(matches, & &1.domain_id))

    related =
      for match <- Enum.take(matches, 5) do
        on_match =
          Enum.filter(apps, fn app -> Enum.any?(app.domains, &(&1.id == match.domain_id)) end)

        Map.put(match, :applications, on_match)
      end

    assign(socket, :related, related)
  end

  # Only notes of this domain can be changed, whatever id the client sends. Who may do it is
  # decided by the policies of the note.
  defp change_note(socket, id, fun) do
    note = Enum.find(socket.assigns.notes, &(to_string(&1.id) == id))

    with false <- is_nil(note),
         {:error, _} <- normalize(fun.(note)) do
      send(self(), {:put_flash, :error, "The note could not be changed."})
    end

    {:noreply, reload(socket)}
  end

  defp open_link?(%{certainty: "assumed", link_expires_at: %DateTime{} = at}),
    do: DateTime.after?(at, DateTime.utc_now())

  defp open_link?(_note), do: false

  defp can_answer?(_note, true, _scope), do: true

  defp can_answer?(%{source_person: %{user_id: id}}, _, %{user: %{id: user_id}}),
    do: id != nil and id == user_id

  defp can_answer?(_note, _can_record?, _scope), do: false

  defp normalize(:ok), do: :ok
  defp normalize({:ok, _}), do: :ok
  defp normalize(error), do: error

  defp authorize(%{assigns: %{can_record?: true}}), do: :ok
  defp authorize(_socket), do: {:error, :forbidden}

  defp reload(socket) do
    assign(socket, :notes, Inventory.list_discovery_notes_for_domain(socket.assigns.domain.id))
  end

  defp actor(socket), do: socket.assigns.current_scope.user

  defp message(:empty), do: "Name an application or write down what you know."
  defp message(:invalid_name), do: "The name needs at least one Latin letter or digit."
  defp message(:invalid_maintainer), do: "The company needs at least one Latin letter or digit."

  defp message(:maintainer_without_application),
    do: "Name the application this company looks after, or mention the company in the text."

  defp message(:forbidden), do: "You don't have permission to record this."

  defp message({:application_exists, app}) do
    "An application called \"#{app.name}\" already exists on another domain. If it is the same one, attach it under Ownership & governance; if not, use a more specific name."
  end

  defp message(_), do: "This could not be saved."

  defp owner_label(domain) do
    names =
      for owner <- [domain.organization, domain.brand], match?(%{id: _}, owner) do
        owner.display_name || owner.name
      end

    if names == [], do: "not known yet", else: Enum.join(names, " · ")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id}>
      <RavnerWeb.DS.card class="p-6">
        <div class="flex flex-wrap items-start justify-between gap-3">
          <div>
            <RavnerWeb.DS.panel_title>What runs here?</RavnerWeb.DS.panel_title>
            <p class="mt-1 text-sm text-(--muted)">
              The application behind {@domain.name}, and who told us.
            </p>
            <p id="discovery-owner" class="mt-1 text-sm text-(--muted)">
              Owned by: {owner_label(@domain)}
            </p>
          </div>
          <RavnerWeb.DS.button
            :if={@can_record? && !@open?}
            id="discovery-open"
            size={:sm}
            phx-click="open"
            phx-target={@myself}
          >
            <.icon name="hero-plus" class="size-3.5" /> Add what you know
          </RavnerWeb.DS.button>
        </div>

        <ul :if={@applications != []} id="discovery-applications" class="mt-4 flex flex-col gap-2">
          <li :for={app <- @applications} class="flex flex-wrap items-center gap-2 text-sm">
            <RavnerWeb.DS.text_link
              navigate={~p"/ownership/applications/#{app.id}"}
              class="font-semibold"
            >
              {app.name}
            </RavnerWeb.DS.text_link>
            <RavnerWeb.DS.tag>
              {if app.app_type == "unknown", do: "type not known", else: app.app_type}
            </RavnerWeb.DS.tag>
            <% certainty = application_certainty(@notes, app.id) %>
            <RavnerWeb.DS.status_badge tone={certainty_tone(certainty)}>
              {certainty_label(certainty)}
            </RavnerWeb.DS.status_badge>
            <.maintained_by organization={app.maintainer_organization} />
          </li>
        </ul>
        <p :if={@applications == []} class="mt-4 text-sm text-(--muted)">
          Nobody has named an application here yet.
        </p>

        <div :if={@related != []} id="discovery-related" class="mt-4">
          <p class="text-sm font-semibold text-(--text-strong)">Possibly the same application as</p>
          <ul class="mt-2 flex flex-col gap-2">
            <li
              :for={match <- @related}
              class="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-(--muted)"
            >
              <RavnerWeb.DS.text_link navigate={~p"/domains/#{match.domain_id}"}>
                {match.name}
              </RavnerWeb.DS.text_link>
              <span class="text-xs">
                {Enum.join(match.reasons, ", ")}{if match.strong?, do: "", else: " (weak clue)"}
              </span>
              <RavnerWeb.DS.button
                :for={app <- match.applications}
                :if={@can_record?}
                id={"discovery-clue-#{match.domain_id}-#{app.id}"}
                size={:xs}
                phx-click="accept_clue"
                phx-value-id={app.id}
                phx-target={@myself}
              >
                Link to {app.name}
              </RavnerWeb.DS.button>
            </li>
          </ul>
        </div>

        <form
          :if={@open?}
          id="discovery-form"
          phx-change="change"
          phx-submit="save"
          phx-target={@myself}
          class="mt-5 flex flex-col gap-4 border-t border-(--border) pt-5"
        >
          <div class="grid gap-4 md:grid-cols-2">
            <RavnerWeb.DS.field
              label="Application"
              for="discovery-application"
              hint="Leave empty if nobody knows"
            >
              <input
                id="discovery-application"
                type="text"
                name="discovery[application_name]"
                value={@params["application_name"]}
                maxlength="255"
                autocomplete="off"
                placeholder="e.g. Partner portal"
                list="discovery-known-applications"
                class="input-line"
              />
              <datalist id="discovery-known-applications">
                <option :for={app <- @applications} value={app.name}></option>
              </datalist>
            </RavnerWeb.DS.field>
            <RavnerWeb.DS.select
              id="discovery-type"
              name="discovery[app_type]"
              label="Type"
              value={@params["app_type"]}
              options={ApplicationOptions.app_types()}
            />
          </div>

          <RavnerWeb.DS.field
            label="Which company maintains it?"
            for="discovery-maintainer"
            hint="A new name is added as a contractor"
          >
            <input
              id="discovery-maintainer"
              type="text"
              name="discovery[maintainer]"
              value={@params["maintainer"]}
              list="discovery-companies"
              maxlength="255"
              autocomplete="off"
              placeholder="e.g. an agency, or your own company"
              class="input-line"
            />
            <datalist id="discovery-companies">
              <option :for={org <- @companies} value={org.name}></option>
            </datalist>
          </RavnerWeb.DS.field>

          <RavnerWeb.DS.field label="What do you know?" for="discovery-body">
            <textarea
              id="discovery-body"
              name="discovery[body]"
              rows="3"
              placeholder="What it does, who built it, who still remembers it"
              class="input-line py-2"
            >{@params["body"]}</textarea>
          </RavnerWeb.DS.field>

          <div class="grid gap-4 md:grid-cols-2">
            <RavnerWeb.DS.field
              label="Who says so?"
              for="discovery-source"
              hint="Any name, also outside the directory"
            >
              <input
                id="discovery-source"
                type="text"
                name="discovery[source]"
                value={@params["source"]}
                list="discovery-people"
                maxlength="255"
                autocomplete="off"
                class="input-line"
              />
              <datalist id="discovery-people">
                <option :for={p <- @people} value={Inventory.discovery_person_label(p)}></option>
              </datalist>
            </RavnerWeb.DS.field>
            <RavnerWeb.DS.select
              id="discovery-certainty"
              name="discovery[certainty]"
              label="How certain is it?"
              value={@params["certainty"]}
              options={[{"Assumed", "assumed"}, {"Confirmed", "confirmed"}]}
            />
          </div>

          <p :if={@error} id="discovery-error" role="alert" class="text-sm text-(--danger)">
            {@error}
          </p>

          <RavnerWeb.DS.form_actions>
            <RavnerWeb.DS.button phx-click="close" phx-target={@myself}>Cancel</RavnerWeb.DS.button>
            <RavnerWeb.DS.button type="submit" variant={:primary} id="discovery-save">
              Save
            </RavnerWeb.DS.button>
          </RavnerWeb.DS.form_actions>
        </form>

        <div :if={@notes != []} class="mt-4 border-t border-(--border)">
          <.discovery_notes notes={@notes}>
            <:actions :let={note}>
              <RavnerWeb.DS.button
                :if={note.certainty == "assumed" && can_answer?(note, @can_record?, @current_scope)}
                id={"discovery-confirm-#{note.id}"}
                size={:xs}
                phx-click="confirm"
                phx-value-id={note.id}
                phx-target={@myself}
              >
                Confirm
              </RavnerWeb.DS.button>
              <RavnerWeb.DS.button
                :if={note.certainty == "assumed" && can_answer?(note, @can_record?, @current_scope)}
                id={"discovery-deny-#{note.id}"}
                size={:xs}
                phx-click="deny"
                phx-value-id={note.id}
                phx-target={@myself}
              >
                Not true
              </RavnerWeb.DS.button>
              <RavnerWeb.DS.button
                :if={@can_record? && note.certainty == "assumed"}
                id={"discovery-link-#{note.id}"}
                size={:xs}
                phx-click="create_link"
                phx-value-id={note.id}
                phx-target={@myself}
                data-confirm={
                  "Anyone with the link sees this domain and this note without logging in, and can answer once within #{DiscoveryLinks.valid_days()} days. An earlier link stops working. Create it?"
                }
              >
                Ask by link
              </RavnerWeb.DS.button>
              <span :if={@can_record? && open_link?(note)}>
                Link open until {Calendar.strftime(note.link_expires_at, "%Y-%m-%d")}
              </span>
              <RavnerWeb.DS.button
                :if={@can_record? && open_link?(note)}
                id={"discovery-revoke-#{note.id}"}
                size={:xs}
                phx-click="revoke_link"
                phx-value-id={note.id}
                phx-target={@myself}
              >
                Withdraw link
              </RavnerWeb.DS.button>
              <RavnerWeb.DS.button
                :if={@can_record?}
                id={"discovery-delete-#{note.id}"}
                size={:xs}
                phx-click="delete"
                phx-value-id={note.id}
                phx-target={@myself}
                data-confirm="Remove this note? The application stays."
              >
                Remove
              </RavnerWeb.DS.button>
            </:actions>
          </.discovery_notes>
          <div :if={@link} id="discovery-new-link" class="border-t border-(--border) pt-4">
            <label for="discovery-link-url" class="form-label">
              Copy the link and send it yourself. It is shown only now.
            </label>
            <p class="mt-1 text-xs text-(--muted)">It asks about: {elem(@link, 0)}</p>
            <input
              id="discovery-link-url"
              type="text"
              readonly
              value={elem(@link, 1)}
              class="input-line mt-2 font-mono text-xs select-all"
            />
          </div>
        </div>
      </RavnerWeb.DS.card>
    </div>
    """
  end
end
